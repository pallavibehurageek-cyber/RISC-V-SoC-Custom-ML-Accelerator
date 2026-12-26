// -----------------------------------------------------------------------------
// 4x4 matrix DDR3 DMA controller
//
// APB-programmed data mover for the active ml_accelerator peripheral.
// It reads two 4x4 INT8 matrices from DDR3, loads the accelerator's internal
// A/B arrays, starts the existing compute engine, then writes sixteen 32-bit
// results to DDR3.
//
// Register map (APB region 0x2, offsets shown relative to 0x200):
//   0x00 CTRL   write bit 0 = start
//   0x04 STATUS read  bit 0 = busy, bit 1 = done, bit 2 = error
//   0x08 SRC_A  read/write, 16-byte aligned DDR3 address
//   0x0C SRC_B  read/write, 16-byte aligned DDR3 address
//   0x10 DST_C  read/write, 16-byte aligned DDR3 address
//   0x14 CYCLES read, elapsed clock cycles for the last/current transfer
//
// Each input matrix occupies one 128-bit DDR3 line (16 packed bytes).
// The output matrix occupies four 128-bit lines (four 32-bit results per line).
// The AXI master side is connected to a dedicated axi_ddr3_adapter instance;
// that adapter performs the clock-domain crossing to the MIG ui_clk domain.
//
// This module does not implement neural-network batching or a general-purpose
// descriptor engine. It specifically moves one 4x4 matrix-multiply operation
// through the accelerator that is already instantiated by this SoC.
// -----------------------------------------------------------------------------
`timescale 1ns / 1ps

module ml_ddr3_dma #(
    parameter [31:0] DDR3_BASE = 32'h1000_0000
) (
    input  wire        pclk,
    input  wire        presetn,
    input  wire [7:0]  paddr,
    input  wire        psel,
    input  wire        penable,
    input  wire        pwrite,
    input  wire [31:0] pwdata,
    output reg  [31:0] prdata,
    output wire        pready,

    // Existing ML accelerator data/control interface.
    output wire        accel_a_we,
    output wire [3:0]  accel_a_addr,
    output wire [7:0]  accel_a_data,
    output wire        accel_b_we,
    output wire [3:0]  accel_b_addr,
    output wire [7:0]  accel_b_data,
    output wire        accel_start,
    input  wire        accel_done,
    output wire [3:0]  accel_c_addr,
    input  wire [31:0] accel_c_data,

    // AXI4-Lite master interface to a dedicated AXI-to-DDR3 adapter.
    output wire [31:0] m_axi_awaddr,
    output wire        m_axi_awvalid,
    input  wire        m_axi_awready,
    output wire [31:0] m_axi_wdata,
    output wire [3:0]  m_axi_wstrb,
    output wire        m_axi_wvalid,
    input  wire        m_axi_wready,
    input  wire [1:0]  m_axi_bresp,
    input  wire        m_axi_bvalid,
    output wire        m_axi_bready,

    output wire [31:0] m_axi_araddr,
    output wire        m_axi_arvalid,
    input  wire        m_axi_arready,
    input  wire [31:0] m_axi_rdata,
    input  wire [1:0]  m_axi_rresp,
    input  wire        m_axi_rvalid,
    output wire        m_axi_rready
);

    localparam [3:0] ST_IDLE       = 4'd0;
    localparam [3:0] ST_A_AR       = 4'd1;
    localparam [3:0] ST_A_R        = 4'd2;
    localparam [3:0] ST_A_LOAD     = 4'd3;
    localparam [3:0] ST_B_AR       = 4'd4;
    localparam [3:0] ST_B_R        = 4'd5;
    localparam [3:0] ST_B_LOAD     = 4'd6;
    localparam [3:0] ST_ACCEL_GO   = 4'd7;
    localparam [3:0] ST_ACCEL_WAIT = 4'd8;
    localparam [3:0] ST_C_CAPTURE  = 4'd9;
    localparam [3:0] ST_C_WRITE    = 4'd10;
    localparam [3:0] ST_C_B        = 4'd11;

    reg [3:0] state;

    reg [31:0] src_a_base;
    reg [31:0] src_b_base;
    reg [31:0] dst_c_base;

    reg [31:0] current_addr;
    reg [31:0] read_word;
    reg [31:0] write_word;

    reg [1:0] word_index;
    reg [1:0] byte_index;
    reg [3:0] output_index;

    reg aw_sent;
    reg w_sent;

    reg busy;
    reg done;
    reg error;
    reg [31:0] cycle_count;

    wire apb_write = psel && penable && pwrite;
    wire start_command = apb_write && (paddr == 8'h00) &&
                         pwdata[0] && (state == ST_IDLE) && !busy;

    // Each input spans 16 bytes; the output spans 64 bytes. Check the
    // complete transfer ranges so a valid start address cannot wrap beyond
    // the 256 MiB DDR3 window.
    wire src_a_valid = (src_a_base[31:28] == DDR3_BASE[31:28]) &&
                       (src_a_base[3:0] == 4'b0000) &&
                       (src_a_base <= 32'h1FFF_FFF0);
    wire src_b_valid = (src_b_base[31:28] == DDR3_BASE[31:28]) &&
                       (src_b_base[3:0] == 4'b0000) &&
                       (src_b_base <= 32'h1FFF_FFF0);
    wire dst_c_valid = (dst_c_base[31:28] == DDR3_BASE[31:28]) &&
                       (dst_c_base[3:0] == 4'b0000) &&
                       (dst_c_base <= 32'h1FFF_FFC0);

    assign pready = 1'b1;

    // APB readback.
    always @* begin
        prdata = 32'd0;
        if (psel && !pwrite) begin
            case (paddr)
                8'h04: prdata = {29'd0, error, done, busy};
                8'h08: prdata = src_a_base;
                8'h0C: prdata = src_b_base;
                8'h10: prdata = dst_c_base;
                8'h14: prdata = cycle_count;
                default: prdata = 32'd0;
            endcase
        end
    end

    // Accelerator loading interface: one byte is written each pclk.
    assign accel_a_we   = (state == ST_A_LOAD);
    assign accel_a_addr = {word_index, byte_index};
    assign accel_a_data = read_word[byte_index*8 +: 8];

    assign accel_b_we   = (state == ST_B_LOAD);
    assign accel_b_addr = {word_index, byte_index};
    assign accel_b_data = read_word[byte_index*8 +: 8];

    assign accel_start  = (state == ST_ACCEL_GO);
    assign accel_c_addr = output_index;

    // AXI read channels.
    assign m_axi_araddr  = current_addr;
    assign m_axi_arvalid = (state == ST_A_AR) || (state == ST_B_AR);
    assign m_axi_rready  = (state == ST_A_R) || (state == ST_B_R);

    // AXI write channels. AW and W are independent handshakes and are kept
    // asserted separately until both have been accepted.
    assign m_axi_awaddr  = current_addr;
    assign m_axi_awvalid = (state == ST_C_WRITE) && !aw_sent;
    assign m_axi_wdata   = write_word;
    assign m_axi_wstrb   = 4'hF;
    assign m_axi_wvalid  = (state == ST_C_WRITE) && !w_sent;
    assign m_axi_bready  = (state == ST_C_B);

    always @(posedge pclk) begin
        if (!presetn) begin
            state        <= ST_IDLE;
            src_a_base   <= DDR3_BASE;
            src_b_base   <= DDR3_BASE + 32'd16;
            dst_c_base   <= DDR3_BASE + 32'd32;
            current_addr <= 32'd0;
            read_word    <= 32'd0;
            write_word   <= 32'd0;
            word_index   <= 2'd0;
            byte_index   <= 2'd0;
            output_index <= 4'd0;
            aw_sent      <= 1'b0;
            w_sent       <= 1'b0;
            busy         <= 1'b0;
            done         <= 1'b0;
            error        <= 1'b0;
            cycle_count  <= 32'd0;
        end else begin
            // APB descriptor registers. A start command is accepted only
            // while idle; descriptors stay stable for the full DMA run.
            if (apb_write && !busy) begin
                case (paddr)
                    8'h08: src_a_base <= pwdata;
                    8'h0C: src_b_base <= pwdata;
                    8'h10: dst_c_base <= pwdata;
                    default: ;
                endcase
            end

            if (busy)
                cycle_count <= cycle_count + 1'b1;

            case (state)
                ST_IDLE: begin
                    busy    <= 1'b0;
                    if (start_command) begin
                        done        <= 1'b0;
                        error       <= 1'b0;
                        cycle_count <= 32'd0;
                        word_index  <= 2'd0;
                        byte_index  <= 2'd0;

                        if (src_a_valid && src_b_valid && dst_c_valid) begin
                            busy         <= 1'b1;
                            current_addr <= src_a_base;
                            state        <= ST_A_AR;
                        end else begin
                            done  <= 1'b1;
                            error <= 1'b1;
                        end
                    end
                end

                ST_A_AR: begin
                    if (m_axi_arvalid && m_axi_arready)
                        state <= ST_A_R;
                end

                ST_A_R: begin
                    if (m_axi_rvalid && m_axi_rready) begin
                        if (m_axi_rresp != 2'b00) begin
                            busy  <= 1'b0;
                            done  <= 1'b1;
                            error <= 1'b1;
                            state <= ST_IDLE;
                        end else begin
                            read_word  <= m_axi_rdata;
                            byte_index <= 2'd0;
                            state      <= ST_A_LOAD;
                        end
                    end
                end

                ST_A_LOAD: begin
                    if (byte_index == 2'd3) begin
                        byte_index <= 2'd0;
                        if (word_index == 2'd3) begin
                            word_index   <= 2'd0;
                            current_addr <= src_b_base;
                            state        <= ST_B_AR;
                        end else begin
                            word_index   <= word_index + 1'b1;
                            current_addr <= src_a_base + {28'd0, word_index + 2'd1, 2'b00};
                            state        <= ST_A_AR;
                        end
                    end else begin
                        byte_index <= byte_index + 1'b1;
                    end
                end

                ST_B_AR: begin
                    if (m_axi_arvalid && m_axi_arready)
                        state <= ST_B_R;
                end

                ST_B_R: begin
                    if (m_axi_rvalid && m_axi_rready) begin
                        if (m_axi_rresp != 2'b00) begin
                            busy  <= 1'b0;
                            done  <= 1'b1;
                            error <= 1'b1;
                            state <= ST_IDLE;
                        end else begin
                            read_word  <= m_axi_rdata;
                            byte_index <= 2'd0;
                            state      <= ST_B_LOAD;
                        end
                    end
                end

                ST_B_LOAD: begin
                    if (byte_index == 2'd3) begin
                        byte_index <= 2'd0;
                        if (word_index == 2'd3) begin
                            word_index <= 2'd0;
                            state      <= ST_ACCEL_GO;
                        end else begin
                            word_index   <= word_index + 1'b1;
                            current_addr <= src_b_base + {28'd0, word_index + 2'd1, 2'b00};
                            state        <= ST_B_AR;
                        end
                    end else begin
                        byte_index <= byte_index + 1'b1;
                    end
                end

                ST_ACCEL_GO: begin
                    // accel_start is asserted for this one pclk interval.
                    state <= ST_ACCEL_WAIT;
                end

                ST_ACCEL_WAIT: begin
                    if (accel_done) begin
                        output_index <= 4'd0;
                        state        <= ST_C_CAPTURE;
                    end
                end

                ST_C_CAPTURE: begin
                    // accel_c_data is selected combinationally by output_index.
                    write_word   <= accel_c_data;
                    current_addr <= dst_c_base + {26'd0, output_index, 2'b00};
                    aw_sent      <= 1'b0;
                    w_sent       <= 1'b0;
                    state        <= ST_C_WRITE;
                end

                ST_C_WRITE: begin
                    if (m_axi_awvalid && m_axi_awready)
                        aw_sent <= 1'b1;
                    if (m_axi_wvalid && m_axi_wready)
                        w_sent <= 1'b1;

                    if ((aw_sent || (m_axi_awvalid && m_axi_awready)) &&
                        (w_sent  || (m_axi_wvalid  && m_axi_wready))) begin
                        state <= ST_C_B;
                    end
                end

                ST_C_B: begin
                    if (m_axi_bvalid && m_axi_bready) begin
                        if (m_axi_bresp != 2'b00) begin
                            busy  <= 1'b0;
                            done  <= 1'b1;
                            error <= 1'b1;
                            state <= ST_IDLE;
                        end else if (output_index == 4'd15) begin
                            busy  <= 1'b0;
                            done  <= 1'b1;
                            state <= ST_IDLE;
                        end else begin
                            output_index <= output_index + 1'b1;
                            state        <= ST_C_CAPTURE;
                        end
                    end
                end

                default: begin
                    state <= ST_IDLE;
                    busy  <= 1'b0;
                    done  <= 1'b1;
                    error <= 1'b1;
                end
            endcase
        end
    end

endmodule
