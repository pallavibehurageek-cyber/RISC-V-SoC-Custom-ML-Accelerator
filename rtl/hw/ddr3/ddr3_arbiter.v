// -----------------------------------------------------------------------------
// DDR3 MIG multi-port request arbiter
//
// Provides round-robin request arbitration in front of the Xilinx MIG native
// application interface. Read requests may be pipelined up to MAX_RD deep.
// Read responses are assumed to return in request order (MIG
// ORDERING_MODE = "NORMAL").
//
// Request-side contract:
//   * Each port holds req_valid and its request fields stable until req_ready.
//   * req_ready is asserted for at most one port per cycle.
//   * A request is accepted when req_valid[port] && req_ready[port].
//
// Response-side contract:
//   * MIG has no response backpressure on app_rd_data_valid.
//   * rsp_valid is a one-cycle, per-port read-response pulse; rsp_data is shared.
//   * wr_done is a one-cycle, per-port write-completion pulse after both MIG
//     write channels accept the same request.
//   * Masters must accept their read response whenever rsp_valid is asserted.
//
// Addressing is configured for a 128-bit BL8 transfer on a x16 DDR3 interface.
// req_line is a 16-byte line address; the low three MIG column bits are zero.
// The 24-bit line address covers a 256 MiB DDR3 address window.
// -----------------------------------------------------------------------------
`timescale 1ns / 1ps

module ddr3_arbiter #(
    parameter integer NPORTS = 2,
    parameter integer MAX_RD  = 32
) (
    input  wire                   clk,
    input  wire                   rst,          // active-high MIG ui_clk reset
    input  wire                   calib_done,

    input  wire [NPORTS-1:0]      req_valid,
    output reg  [NPORTS-1:0]      req_ready,
    input  wire [NPORTS-1:0]      req_write,
    input  wire [NPORTS*24-1:0]  req_line,
    input  wire [NPORTS*128-1:0] req_wdata,
    input  wire [NPORTS*16-1:0]  req_wmask,     // 1 = mask/disable byte

    output reg  [NPORTS-1:0]      rsp_valid,
    output reg  [NPORTS-1:0]      wr_done,       // write reached MIG command + data handshakes
    output reg  [127:0]           rsp_data,

    output wire [27:0]            app_addr,
    output wire [2:0]             app_cmd,
    output wire                   app_en,
    output wire [127:0]           app_wdf_data,
    output wire                   app_wdf_end,
    output wire [15:0]            app_wdf_mask,
    output wire                   app_wdf_wren,
    input  wire [127:0]           app_rd_data,
    input  wire                   app_rd_data_valid,
    input  wire                   app_rdy,
    input  wire                   app_wdf_rdy
);

    localparam integer PORT_W  = (NPORTS > 1) ? $clog2(NPORTS) : 1;
    localparam integer TAG_W   = (MAX_RD > 1) ? $clog2(MAX_RD) : 1;
    localparam integer COUNT_W = $clog2(MAX_RD + 1);

    localparam [2:0] CMD_WRITE = 3'b000;
    localparam [2:0] CMD_READ  = 3'b001;

    // One-entry output register. It allows selection of the next request
    // while the current command is being accepted by MIG.
    reg               slot_valid;
    reg               slot_write;
    reg  [23:0]       slot_line;
    reg  [127:0]      slot_wdata;
    reg  [15:0]       slot_wmask;
    reg  [PORT_W-1:0] slot_port;

    // A write occupies this slot until the independent MIG command and
    // write-data channels have both completed their VALID/READY handshakes.
    reg slot_cmd_sent;
    reg slot_wdf_sent;

    // MIG command and write-data channels are independent. Keep each VALID
    // asserted until that channel individually observes READY. The slot is
    // released only after both handshakes for a write have completed.
    assign app_en       = slot_valid && !slot_cmd_sent;
    assign app_cmd      = slot_write ? CMD_WRITE : CMD_READ;
    assign app_addr     = {1'b0, slot_line, 3'b000};
    assign app_wdf_wren = slot_valid && slot_write && !slot_wdf_sent;
    assign app_wdf_end  = app_wdf_wren;

    wire cmd_fire = app_en && app_rdy;
    wire wdf_fire = app_wdf_wren && app_wdf_rdy;
    wire slot_fire = slot_valid &&
                     (slot_write
                        ? ((slot_cmd_sent || cmd_fire) &&
                           (slot_wdf_sent || wdf_fire))
                        : cmd_fire);
    assign app_wdf_data = slot_wdata;
    assign app_wdf_mask = slot_wmask;

    wire slot_available = !slot_valid || slot_fire;

    // Credits include reads waiting in the output slot as well as reads
    // already accepted by MIG. This prevents over-issuing when MIG stalls.
    reg  [COUNT_W-1:0] rd_count;
    wire               rd_credit_available = (rd_count < MAX_RD);

    // Round-robin request selection.
    reg  [PORT_W-1:0] last_grant;
    reg  [NPORTS-1:0] eligible;
    reg  [PORT_W-1:0] grant_port;
    reg               grant_valid;
    integer           i;
    integer           scan_port;

    always @* begin
        for (i = 0; i < NPORTS; i = i + 1) begin
            eligible[i] = req_valid[i] &&
                          (req_write[i] || rd_credit_available) &&
                          calib_done && !rst && slot_available;
        end

        grant_valid = 1'b0;
        grant_port  = {PORT_W{1'b0}};
        scan_port   = 0;

        // Start immediately after the port that received the previous grant.
        for (i = 1; i <= NPORTS; i = i + 1) begin
            scan_port = (last_grant + i) % NPORTS;
            if (!grant_valid && eligible[scan_port]) begin
                grant_valid = 1'b1;
                grant_port  = scan_port[PORT_W-1:0];
            end
        end

        req_ready = {NPORTS{1'b0}};
        if (grant_valid)
            req_ready[grant_port] = 1'b1;
    end

    wire reserve_read  = grant_valid && !req_write[grant_port];
    wire response_fire = app_rd_data_valid && (rd_count != 0);

    // MIG returns read data in command order. The tag FIFO records which
    // request port owns each accepted read response.
    reg [PORT_W-1:0] tag_mem [0:MAX_RD-1];
    reg [TAG_W-1:0]  tag_wr_ptr;
    reg [TAG_W-1:0]  tag_rd_ptr;

    initial begin
        if (NPORTS < 1) begin
            $display("ERROR: ddr3_arbiter NPORTS must be at least 1");
            $finish;
        end
        if (MAX_RD < 2 || MAX_RD > 32 ||
            ((MAX_RD & (MAX_RD - 1)) != 0)) begin
            $display("ERROR: ddr3_arbiter MAX_RD must be a power of two from 2 to 32");
            $finish;
        end
    end

    always @(posedge clk) begin
        rsp_valid <= {NPORTS{1'b0}};
        wr_done   <= {NPORTS{1'b0}};

        if (rst) begin
            slot_valid    <= 1'b0;
            slot_write    <= 1'b0;
            slot_cmd_sent <= 1'b0;
            slot_wdf_sent <= 1'b0;
            slot_line  <= 24'd0;
            slot_wdata <= 128'd0;
            slot_wmask <= 16'd0;
            slot_port  <= {PORT_W{1'b0}};

            last_grant <= {PORT_W{1'b0}};
            rd_count   <= {COUNT_W{1'b0}};
            tag_wr_ptr <= {TAG_W{1'b0}};
            tag_rd_ptr <= {TAG_W{1'b0}};
            rsp_data   <= 128'd0;
        end else begin
            rsp_data <= app_rd_data;

            // Refill the output slot whenever it is empty or its old command
            // is accepted by MIG.
            if (slot_available) begin
                slot_valid    <= grant_valid;
                slot_cmd_sent <= 1'b0;
                slot_wdf_sent <= 1'b0;
                if (grant_valid) begin
                    slot_write <= req_write[grant_port];
                    slot_line  <= req_line [grant_port*24  +: 24];
                    slot_wdata <= req_wdata[grant_port*128 +: 128];
                    slot_wmask <= req_wmask[grant_port*16  +: 16];
                    slot_port  <= grant_port;
                    last_grant <= grant_port;
                end
            end

            // Track the two independent MIG input-channel handshakes while
            // this request remains in the output slot.
            if (!slot_available) begin
                if (cmd_fire) slot_cmd_sent <= 1'b1;
                if (wdf_fire) slot_wdf_sent <= 1'b1;
            end

            // Record the destination for reads. Writes receive an explicit
            // completion pulse only after both MIG input channels handshake.
            if (slot_fire && !slot_write) begin
                tag_mem[tag_wr_ptr] <= slot_port;
                tag_wr_ptr <= tag_wr_ptr + 1'b1;
            end else if (slot_fire && slot_write) begin
                wr_done[slot_port] <= 1'b1;
            end

            // Route each returned read beat to its originating request port.
            if (response_fire) begin
                rsp_valid[tag_mem[tag_rd_ptr]] <= 1'b1;
                tag_rd_ptr <= tag_rd_ptr + 1'b1;
            end

            // Reserve a credit when a read enters the output slot and release
            // it when its corresponding MIG read response returns.
            case ({reserve_read, response_fire})
                2'b10: rd_count <= rd_count + 1'b1;
                2'b01: rd_count <= rd_count - 1'b1;
                default: rd_count <= rd_count;
            end
        end
    end

`ifndef SYNTHESIS
    always @(posedge clk) begin
        if (!rst && app_rd_data_valid && (rd_count == 0))
            $display("%t ERROR ddr3_arbiter: read response without an outstanding read", $time);
    end
`endif

endmodule
