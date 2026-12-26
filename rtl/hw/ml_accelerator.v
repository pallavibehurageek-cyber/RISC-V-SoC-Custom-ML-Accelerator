`timescale 1ns / 1ps

// =========================================================================
// Module: ml_accelerator (The Final Unified Peripheral)
// Theory: Combines the APB Slave interface and the Matrix FSM into one block.
// =========================================================================
module ml_accelerator (
    input  wire        pclk,
    input  wire        presetn,
    input  wire [7:0]  paddr,   // 8-bit address (covers 0x00 to 0xFF)
    input  wire        psel,
    input  wire        penable,
    input  wire        pwrite,
    input  wire [31:0] pwdata,
    output reg  [31:0] prdata,
    output wire        pready,

    // Dedicated data path used by the DDR3 DMA controller.
    input  wire        dma_a_we,
    input  wire [3:0]  dma_a_addr,
    input  wire [7:0]  dma_a_data,
    input  wire        dma_b_we,
    input  wire [3:0]  dma_b_addr,
    input  wire [7:0]  dma_b_data,
    input  wire        dma_start,
    output wire        dma_done,
    output wire        dma_busy,
    input  wire [3:0]  dma_c_addr,
    output wire [31:0] dma_c_data
);

    // -------------------------------------------------------------------------
    // 1. The Memory Registers
    // -------------------------------------------------------------------------
    reg [31:0] reg_ctrl;
    reg [31:0] reg_status;

    reg [7:0]  matrix_a [0:15];
    reg [7:0]  matrix_b [0:15];
    reg [31:0] matrix_c [0:15];

    assign pready = 1'b1; // We are always ready for APB traffic

    assign dma_busy = (reg_status == 32'd2);
    assign dma_done = (reg_status == 32'd1);
    assign dma_c_data = matrix_c[dma_c_addr];

    // -------------------------------------------------------------------------
    // 2. APB Write Logic (CPU uploading data to hardware)
    // -------------------------------------------------------------------------
    always @(posedge pclk) begin
        if (~presetn) begin
            reg_ctrl <= 0;
        end else begin
            // Auto-clear CTRL so it acts like a push-button, not a toggle switch
            if (reg_ctrl == 32'd1) reg_ctrl <= 0;

            if (psel && penable && pwrite && paddr == 8'h00)
                reg_ctrl <= pwdata;

            // The DMA owns the matrix input arrays while it is loading a
            // DDR3-resident operation. APB CPU writes remain supported.
            if (dma_a_we)
                matrix_a[dma_a_addr] <= dma_a_data;
            else if (psel && penable && pwrite &&
                     paddr >= 8'h40 && paddr <= 8'h7C)
                matrix_a[(paddr - 8'h40) >> 2] <= pwdata[7:0];

            if (dma_b_we)
                matrix_b[dma_b_addr] <= dma_b_data;
            else if (psel && penable && pwrite &&
                     paddr >= 8'h80 && paddr <= 8'hBC)
                matrix_b[(paddr - 8'h80) >> 2] <= pwdata[7:0];

            // DMA start has priority over a simultaneous APB control write.
            if (dma_start)
                reg_ctrl <= 32'd1;
        end
    end

    // -------------------------------------------------------------------------
    // 3. APB Read Logic (CPU reading data from hardware)
    // -------------------------------------------------------------------------
    always @(*) begin
        prdata = 32'd0;
        if (psel && !pwrite) begin
            if (paddr == 8'h00) prdata = reg_ctrl;
            else if (paddr == 8'h04) prdata = reg_status;
            else if (paddr >= 8'h40 && paddr <= 8'h7C) prdata = {24'd0, matrix_a[(paddr - 8'h40) >> 2]};
            else if (paddr >= 8'h80 && paddr <= 8'hBC) prdata = {24'd0, matrix_b[(paddr - 8'h80) >> 2]};
            else if (paddr >= 8'hC0 && paddr <= 8'hFC) prdata = matrix_c[(paddr - 8'hC0) >> 2];
        end
    end

    // -------------------------------------------------------------------------
    // 4. The Math FSM & MAC Unit (Copied from yesterday)
    // -------------------------------------------------------------------------
    localparam [2:0] STATE_IDLE = 3'd0;
    localparam [2:0] STATE_PREP = 3'd1;
    localparam [2:0] STATE_CALC = 3'd2;
    localparam [2:0] STATE_SAVE = 3'd3;
    localparam [2:0] STATE_DONE = 3'd4;

    reg [2:0] state;
    reg [2:0] row, col, k;

    reg        mac_en, mac_clear;
    reg  [7:0] mac_weight, mac_act;
    wire [31:0] mac_result;

    mac_unit core_mac (
        .clk(pclk), .rstn(presetn), .en(mac_en), .clear(mac_clear),
        .weight(mac_weight), .act(mac_act), .accumulator(mac_result)
    );

    // The MAC consumes registered operands one clock after they are loaded.
    // PREP clears the accumulator and presents product 0; CALC presents the
    // remaining products; SAVE captures the accumulator after product 3.
    always @(posedge pclk) begin
        if (~presetn) begin
            state <= STATE_IDLE;
            reg_status <= 32'd0;
            row <= 0;
            col <= 0;
            k <= 0;
            mac_en <= 0;
            mac_clear <= 1;
            mac_weight <= 8'd0;
            mac_act <= 8'd0;
        end else begin
            case (state)
                STATE_IDLE: begin
                    mac_en <= 1'b0;
                    if (reg_ctrl == 32'd1) begin
                        reg_status <= 32'd2; // BUSY
                        row <= 0;
                        col <= 0;
                        k <= 0;
                        mac_clear <= 1'b1;
                        state <= STATE_PREP;
                    end else begin
                        reg_status <= 32'd0; // IDLE
                    end
                end

                STATE_PREP: begin
                    // On this edge the MAC observes mac_clear=1 and resets.
                    // The first operand is ready for the following CALC edge.
                    mac_clear <= 1'b0;
                    mac_en <= 1'b1;
                    k <= 0;
                    mac_weight <= matrix_a[(row * 4)];
                    mac_act <= matrix_b[col];
                    state <= STATE_CALC;
                end

                STATE_CALC: begin
                    if (k == 3) begin
                        // The MAC consumes the fourth product on this edge.
                        // SAVE captures the updated accumulator next cycle.
                        mac_en <= 1'b0;
                        state <= STATE_SAVE;
                    end else begin
                        k <= k + 1'b1;
                        mac_weight <= matrix_a[(row * 4) + k + 1'b1];
                        mac_act <= matrix_b[((k + 1'b1) * 4) + col];
                    end
                end

                STATE_SAVE: begin
                    matrix_c[(row * 4) + col] <= mac_result;
                    mac_clear <= 1'b1;
                    mac_en <= 1'b0;

                    if (col == 3) begin
                        col <= 0;
                        if (row == 3) begin
                            state <= STATE_DONE;
                        end else begin
                            row <= row + 1'b1;
                            state <= STATE_PREP;
                        end
                    end else begin
                        col <= col + 1'b1;
                        state <= STATE_PREP;
                    end
                end

                STATE_DONE: begin
                    mac_en <= 1'b0;
                    reg_status <= 32'd1; // DONE
                    if (reg_ctrl == 32'd0)
                        state <= STATE_IDLE;
                end

                default: begin
                    state <= STATE_IDLE;
                    mac_en <= 1'b0;
                    mac_clear <= 1'b1;
                    reg_status <= 32'd0;
                end
            endcase
        end
    end

endmodule
