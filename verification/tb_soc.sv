`timescale 1ns / 1ps

module tb_soc;

    reg clk;
    reg rstn;
    wire uart_tx_out;

    // Behavioral MIG model supplies a DDR3 ui_clk and native application
    // interface so the complete SoC can elaborate without a board-specific MIG.
    wire         ddr_ui_clk;
    wire         ddr_ui_clk_sync_rst;
    wire         ddr_init_calib_complete;
    wire [27:0]  ddr_app_addr;
    wire [2:0]   ddr_app_cmd;
    wire         ddr_app_en;
    wire [127:0] ddr_app_wdf_data;
    wire         ddr_app_wdf_end;
    wire [15:0]  ddr_app_wdf_mask;
    wire         ddr_app_wdf_wren;
    wire [127:0] ddr_app_rd_data;
    wire         ddr_app_rd_data_valid;
    wire         ddr_app_rdy;
    wire         ddr_app_wdf_rdy;

    mig_ui_model #(
        .SEED(17),
        .RDY_PCT(75),
        .WDF_PCT(80)
    ) ddr_model (
        .ui_clk(ddr_ui_clk),
        .ui_clk_sync_rst(ddr_ui_clk_sync_rst),
        .init_calib_complete(ddr_init_calib_complete),
        .app_addr(ddr_app_addr),
        .app_cmd(ddr_app_cmd),
        .app_en(ddr_app_en),
        .app_wdf_data(ddr_app_wdf_data),
        .app_wdf_end(ddr_app_wdf_end),
        .app_wdf_mask(ddr_app_wdf_mask),
        .app_wdf_wren(ddr_app_wdf_wren),
        .app_rd_data(ddr_app_rd_data),
        .app_rd_data_valid(ddr_app_rd_data_valid),
        .app_rdy(ddr_app_rdy),
        .app_wdf_rdy(ddr_app_wdf_rdy)
    );

    soc_top uut (
        .clk(clk),
        .rstn(rstn),
        .uart_tx_out(uart_tx_out),

        .ddr_ui_clk(ddr_ui_clk),
        .ddr_ui_clk_sync_rst(ddr_ui_clk_sync_rst),
        .ddr_init_calib_complete(ddr_init_calib_complete),
        .ddr_app_addr(ddr_app_addr),
        .ddr_app_cmd(ddr_app_cmd),
        .ddr_app_en(ddr_app_en),
        .ddr_app_wdf_data(ddr_app_wdf_data),
        .ddr_app_wdf_end(ddr_app_wdf_end),
        .ddr_app_wdf_mask(ddr_app_wdf_mask),
        .ddr_app_wdf_wren(ddr_app_wdf_wren),
        .ddr_app_rd_data(ddr_app_rd_data),
        .ddr_app_rd_data_valid(ddr_app_rd_data_valid),
        .ddr_app_rdy(ddr_app_rdy),
        .ddr_app_wdf_rdy(ddr_app_wdf_rdy)
    );

    integer result_index;
    integer result_errors = 0;

    // 100 MHz CPU clock.
    always #5 clk = ~clk;

    initial begin
        clk = 0;
        rstn = 0;

        $display("\n--- Holding CPU in reset ---");
        #50 rstn = 1;
        $display("--- CPU reset released ---");

        // Allow the bare-metal DDR3 DMA demo and its UART result dump to
        // complete at 115200 baud (the test uses a 100 MHz CPU clock).
        #30000000;

        // Check the sixteen DDR3 result words from the firmware's A=1.0,
        // B=2.0 test: each 4-term dot product is 0x00000800 in raw Q8.8.
        for (result_index = 0; result_index < 16; result_index = result_index + 1) begin
            if (ddr_model.mem_data[2 + (result_index / 4)]
                [(result_index % 4)*32 +: 32] !== 32'h0000_0800) begin
                result_errors = result_errors + 1;
                $display("DDR3 result mismatch at C[%0d]: %h (expected 00000800)",
                         result_index,
                         ddr_model.mem_data[2 + (result_index / 4)]
                         [(result_index % 4)*32 +: 32]);
            end
        end

        $display("\n--- SoC simulation finished ---");
        if (ddr_model.error_count == 0)
            $display("DDR MIG model: no protocol/model errors");
        else
            $display("DDR MIG model reported %0d errors", ddr_model.error_count);

        if ((result_errors == 0) && (ddr_model.error_count == 0))
            $display("=== SOC DDR3 DMA TEST PASSED ===");
        else
            $display("=== SOC DDR3 DMA TEST FAILED: result errors=%0d MIG errors=%0d ===",
                     result_errors, ddr_model.error_count);
        $finish;
    end

endmodule
