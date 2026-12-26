// -----------------------------------------------------------------------------
// AXI4-Lite to DDR3 request adapter
//
// This module connects the existing PicoRV32 AXI4-Lite memory bus to one
// request port of ddr3_arbiter. It is deliberately cacheless in this first
// integration step: every AXI read/write maps to one 128-bit DDR3 BL8 line.
//
// CPU/AXI side:
//   * one outstanding transaction at a time;
//   * AW and W may arrive independently, as required by AXI4-Lite;
//   * byte strobes are translated into the 16-byte MIG write mask;
//   * B/R responses are held until their AXI ready handshakes.
//
// MIG/ui_clk side:
//   * bundled-data toggle CDC carries one transaction to the arbiter port;
//   * a write completes only after the arbiter reports that MIG accepted both
//     the command and write-data channels;
//   * a read completes when the arbiter routes the corresponding read data.
//
// Address mapping:
//   * 0x1000_0000 .. 0x1FFF_FFFF is a 256 MiB DDR3 window;
//   * address[27:4] selects a 16-byte line;
//   * address[3:2] selects the 32-bit word within that line;
//   * address[1:0] is ignored (normal aligned word accesses expected).
//
// The CDC assumes a common system reset for aresetn and ui_clk_sync_rst.
// The CPU-side transaction fields remain stable until the ui_clk side accepts
// the request; the read-data line remains stable until the completion toggle
// has crossed back into the AXI clock domain.
// -----------------------------------------------------------------------------
`timescale 1ns / 1ps

module axi_ddr3_adapter #(
    parameter [31:0] DDR3_BASE = 32'h1000_0000
) (
    input  wire         aclk,
    input  wire         aresetn,

    input  wire [31:0]  s_axi_awaddr,
    input  wire         s_axi_awvalid,
    output wire         s_axi_awready,

    input  wire [31:0]  s_axi_wdata,
    input  wire [3:0]   s_axi_wstrb,
    input  wire         s_axi_wvalid,
    output wire         s_axi_wready,

    output reg  [1:0]   s_axi_bresp,
    output reg          s_axi_bvalid,
    input  wire         s_axi_bready,

    input  wire [31:0]  s_axi_araddr,
    input  wire         s_axi_arvalid,
    output wire         s_axi_arready,

    output reg  [31:0]  s_axi_rdata,
    output reg  [1:0]   s_axi_rresp,
    output reg          s_axi_rvalid,
    input  wire         s_axi_rready,

    input  wire         ui_clk,
    input  wire         ui_clk_sync_rst,

    output reg          p_valid,
    input  wire         p_ready,
    output reg          p_write,
    output reg  [23:0]  p_line,
    output reg  [127:0] p_wdata,
    output reg  [15:0]  p_wmask,
    input  wire         p_rsp_valid,
    input  wire         p_wr_done,
    input  wire [127:0] p_rsp_data
);

    localparam [1:0] RESP_OKAY   = 2'b00;
    localparam [1:0] RESP_DECERR = 2'b11;

    localparam [1:0] U_IDLE  = 2'd0;
    localparam [1:0] U_REQ   = 2'd1;
    localparam [1:0] U_RSP   = 2'd2;
    localparam [1:0] U_WWAIT = 2'd3;

    // -------------------------------------------------------------------------
    // AXI clock domain: independently capture AW and W, then launch one
    // bundled-data request after both halves of a write are present.
    // -------------------------------------------------------------------------
    reg [31:0] awaddr_hold;
    reg [31:0] wdata_hold;
    reg [3:0]  wstrb_hold;
    reg        aw_pending;
    reg        w_pending;

    reg        cpu_active;
    reg        cpu_write_active;
    reg [1:0]  cpu_read_lane;

    reg        start_toggle;
    reg        done_toggle;
    reg        tx_write;
    reg [23:0] tx_line;
    reg [1:0]  tx_lane;
    reg [31:0] tx_wdata;
    reg [3:0]  tx_wstrb;

    wire cpu_bus_idle = !cpu_active && !s_axi_bvalid && !s_axi_rvalid;

    // Give a pending write priority over a new read. AW and W are still
    // independently accepted, including when only one channel is valid.
    assign s_axi_awready = cpu_bus_idle && !aw_pending;
    assign s_axi_wready  = cpu_bus_idle && !w_pending;
    assign s_axi_arready = cpu_bus_idle && !aw_pending && !w_pending &&
                           !s_axi_awvalid && !s_axi_wvalid;

    // Completion toggle synchronizer back into aclk.
    reg done_sync1;
    reg done_sync2;
    reg done_sync2_d;

    wire done_pulse = done_sync2 ^ done_sync2_d;

    // Stable read line crosses as bundled data with done_toggle.
    reg [127:0] rx_line_hold;

    always @(posedge aclk) begin
        if (!aresetn) begin
            done_sync1   <= 1'b0;
            done_sync2   <= 1'b0;
            done_sync2_d <= 1'b0;
        end else begin
            done_sync1   <= done_toggle;
            done_sync2   <= done_sync1;
            done_sync2_d <= done_sync2;
        end
    end

    always @(posedge aclk) begin
        if (!aresetn) begin
            awaddr_hold     <= 32'd0;
            wdata_hold      <= 32'd0;
            wstrb_hold      <= 4'd0;
            aw_pending      <= 1'b0;
            w_pending       <= 1'b0;

            cpu_active      <= 1'b0;
            cpu_write_active<= 1'b0;
            cpu_read_lane   <= 2'd0;

            start_toggle    <= 1'b0;
            tx_write        <= 1'b0;
            tx_line         <= 24'd0;
            tx_lane         <= 2'd0;
            tx_wdata        <= 32'd0;
            tx_wstrb        <= 4'd0;

            s_axi_bresp     <= RESP_OKAY;
            s_axi_bvalid    <= 1'b0;
            s_axi_rdata     <= 32'd0;
            s_axi_rresp     <= RESP_OKAY;
            s_axi_rvalid    <= 1'b0;
        end else begin
            // Retire AXI responses only on their VALID/READY handshake.
            if (s_axi_bvalid && s_axi_bready)
                s_axi_bvalid <= 1'b0;
            if (s_axi_rvalid && s_axi_rready)
                s_axi_rvalid <= 1'b0;

            // Capture the two independent write channels.
            if (s_axi_awvalid && s_axi_awready) begin
                awaddr_hold <= s_axi_awaddr;
                aw_pending  <= 1'b1;
            end

            if (s_axi_wvalid && s_axi_wready) begin
                wdata_hold <= s_axi_wdata;
                wstrb_hold <= s_axi_wstrb;
                w_pending  <= 1'b1;
            end

            // A read has priority only when no write half is being collected.
            if (s_axi_arvalid && s_axi_arready) begin
                if (s_axi_araddr[31:28] != DDR3_BASE[31:28]) begin
                    s_axi_rdata  <= 32'd0;
                    s_axi_rresp  <= RESP_DECERR;
                    s_axi_rvalid <= 1'b1;
                end else begin
                    cpu_active       <= 1'b1;
                    cpu_write_active <= 1'b0;
                    cpu_read_lane    <= s_axi_araddr[3:2];

                    tx_write      <= 1'b0;
                    tx_line       <= s_axi_araddr[27:4];
                    tx_lane       <= s_axi_araddr[3:2];
                    tx_wdata      <= 32'd0;
                    tx_wstrb      <= 4'd0;
                    start_toggle  <= ~start_toggle;
                end
            end else if (aw_pending && w_pending && !cpu_active &&
                         !s_axi_bvalid && !s_axi_rvalid) begin
                // Both write channels were captured on previous cycles.
                aw_pending <= 1'b0;
                w_pending  <= 1'b0;

                if (awaddr_hold[31:28] != DDR3_BASE[31:28]) begin
                    s_axi_bresp  <= RESP_DECERR;
                    s_axi_bvalid <= 1'b1;
                end else begin
                    cpu_active       <= 1'b1;
                    cpu_write_active <= 1'b1;

                    tx_write      <= 1'b1;
                    tx_line       <= awaddr_hold[27:4];
                    tx_lane       <= awaddr_hold[3:2];
                    tx_wdata      <= wdata_hold;
                    tx_wstrb      <= wstrb_hold;
                    start_toggle  <= ~start_toggle;
                end
            end

            // The done toggle is generated only after the ui_clk side has
            // accepted the write request or returned the read line.
            if (done_pulse && cpu_active) begin
                cpu_active <= 1'b0;
                if (cpu_write_active) begin
                    s_axi_bresp  <= RESP_OKAY;
                    s_axi_bvalid <= 1'b1;
                end else begin
                    s_axi_rdata  <= rx_line_hold[cpu_read_lane*32 +: 32];
                    s_axi_rresp  <= RESP_OKAY;
                    s_axi_rvalid <= 1'b1;
                end
            end
        end
    end

    // -------------------------------------------------------------------------
    // MIG ui_clk domain: synchronize the request toggle, present a stable
    // arbiter-port request, and wait for acceptance / read response.
    // -------------------------------------------------------------------------
    reg start_sync1;
    reg start_sync2;
    reg last_start_seen;

    reg [1:0] ui_state;

    always @(posedge ui_clk) begin
        if (ui_clk_sync_rst) begin
            start_sync1   <= 1'b0;
            start_sync2   <= 1'b0;
            last_start_seen <= 1'b0;

            done_toggle   <= 1'b0;
            ui_state      <= U_IDLE;

            p_valid       <= 1'b0;
            p_write       <= 1'b0;
            p_line        <= 24'd0;
            p_wdata       <= 128'd0;
            p_wmask       <= 16'hFFFF;

            rx_line_hold  <= 128'd0;
        end else begin
            start_sync1 <= start_toggle;
            start_sync2 <= start_sync1;

            case (ui_state)
                U_IDLE: begin
                    if (start_sync2 != last_start_seen) begin
                        last_start_seen <= start_sync2;

                        p_valid <= 1'b1;
                        p_write <= tx_write;
                        p_line  <= tx_line;
                        p_wdata <= {4{tx_wdata}};

                        // MIG mask convention: 1 means that byte is disabled.
                        p_wmask <= 16'hFFFF;
                        if (tx_write) begin
                            case (tx_lane)
                                2'd0: p_wmask[3:0]   <= ~tx_wstrb;
                                2'd1: p_wmask[7:4]   <= ~tx_wstrb;
                                2'd2: p_wmask[11:8]  <= ~tx_wstrb;
                                2'd3: p_wmask[15:12] <= ~tx_wstrb;
                            endcase
                        end

                        ui_state <= U_REQ;
                    end
                end

                U_REQ: begin
                    if (p_valid && p_ready) begin
                        p_valid <= 1'b0;
                        if (p_write)
                            ui_state <= U_WWAIT;
                        else
                            ui_state <= U_RSP;
                    end
                end

                U_WWAIT: begin
                    // The arbiter acknowledges writes only after MIG has
                    // accepted both the command and its write-data beat.
                    if (p_wr_done) begin
                        done_toggle <= ~done_toggle;
                        ui_state <= U_IDLE;
                    end
                end

                U_RSP: begin
                    if (p_rsp_valid) begin
                        rx_line_hold <= p_rsp_data;
                        done_toggle  <= ~done_toggle;
                        ui_state     <= U_IDLE;
                    end
                end

                default: begin
                    p_valid  <= 1'b0;
                    ui_state <= U_IDLE;
                end
            endcase
        end
    end

endmodule
