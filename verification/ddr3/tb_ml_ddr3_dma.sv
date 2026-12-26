`timescale 1ns / 1ps

module tb_ml_ddr3_dma;

    reg clk = 1'b0;
    reg resetn = 1'b0;
    always #5 clk = ~clk;

    wire ui_clk;
    wire ui_reset;
    wire calib_done;

    wire [27:0] app_addr;
    wire [2:0] app_cmd;
    wire app_en;
    wire [127:0] app_wdf_data;
    wire app_wdf_end;
    wire [15:0] app_wdf_mask;
    wire app_wdf_wren;
    wire [127:0] app_rd_data;
    wire app_rd_data_valid;
    wire app_rdy;
    wire app_wdf_rdy;

    reg [7:0] paddr = 8'd0;
    reg psel = 1'b0;
    reg penable = 1'b0;
    reg pwrite = 1'b0;
    reg [31:0] pwdata = 32'd0;
    wire [31:0] prdata;
    wire pready;

    wire accel_a_we, accel_b_we, accel_start;
    wire [3:0] accel_a_addr, accel_b_addr, accel_c_addr;
    wire [7:0] accel_a_data, accel_b_data;
    wire [31:0] accel_c_data;
    wire accel_done, accel_busy;

    wire [31:0] axi_awaddr, axi_wdata, axi_araddr, axi_rdata;
    wire [3:0] axi_wstrb;
    wire [1:0] axi_bresp, axi_rresp;
    wire axi_awvalid, axi_awready;
    wire axi_wvalid, axi_wready;
    wire axi_bvalid, axi_bready;
    wire axi_arvalid, axi_arready;
    wire axi_rvalid, axi_rready;

    wire p_valid, p_ready, p_write;
    wire [23:0] p_line;
    wire [127:0] p_wdata, rsp_data;
    wire [15:0] p_wmask;
    wire rsp_valid, wr_done;

    integer errors = 0;
    integer i;
    reg [31:0] status_value;
    integer timeout_cycles;

    mig_ui_model #(
        .SEED(53),
        .RDY_PCT(70),
        .WDF_PCT(75),
        .LAT_MIN(8),
        .LAT_RAND(11)
    ) u_mig (
        .ui_clk(ui_clk),
        .ui_clk_sync_rst(ui_reset),
        .init_calib_complete(calib_done),
        .app_addr(app_addr),
        .app_cmd(app_cmd),
        .app_en(app_en),
        .app_wdf_data(app_wdf_data),
        .app_wdf_end(app_wdf_end),
        .app_wdf_mask(app_wdf_mask),
        .app_wdf_wren(app_wdf_wren),
        .app_rd_data(app_rd_data),
        .app_rd_data_valid(app_rd_data_valid),
        .app_rdy(app_rdy),
        .app_wdf_rdy(app_wdf_rdy)
    );

    ml_accelerator u_accel (
        .pclk(clk),
        .presetn(resetn),
        .paddr(8'd0),
        .psel(1'b0),
        .penable(1'b0),
        .pwrite(1'b0),
        .pwdata(32'd0),
        .prdata(),
        .pready(),

        .dma_a_we(accel_a_we),
        .dma_a_addr(accel_a_addr),
        .dma_a_data(accel_a_data),
        .dma_b_we(accel_b_we),
        .dma_b_addr(accel_b_addr),
        .dma_b_data(accel_b_data),
        .dma_start(accel_start),
        .dma_done(accel_done),
        .dma_busy(accel_busy),
        .dma_c_addr(accel_c_addr),
        .dma_c_data(accel_c_data)
    );

    ml_ddr3_dma u_dma (
        .pclk(clk),
        .presetn(resetn),
        .paddr(paddr),
        .psel(psel),
        .penable(penable),
        .pwrite(pwrite),
        .pwdata(pwdata),
        .prdata(prdata),
        .pready(pready),

        .accel_a_we(accel_a_we),
        .accel_a_addr(accel_a_addr),
        .accel_a_data(accel_a_data),
        .accel_b_we(accel_b_we),
        .accel_b_addr(accel_b_addr),
        .accel_b_data(accel_b_data),
        .accel_start(accel_start),
        .accel_done(accel_done),
        .accel_c_addr(accel_c_addr),
        .accel_c_data(accel_c_data),

        .m_axi_awaddr(axi_awaddr),
        .m_axi_awvalid(axi_awvalid),
        .m_axi_awready(axi_awready),
        .m_axi_wdata(axi_wdata),
        .m_axi_wstrb(axi_wstrb),
        .m_axi_wvalid(axi_wvalid),
        .m_axi_wready(axi_wready),
        .m_axi_bresp(axi_bresp),
        .m_axi_bvalid(axi_bvalid),
        .m_axi_bready(axi_bready),
        .m_axi_araddr(axi_araddr),
        .m_axi_arvalid(axi_arvalid),
        .m_axi_arready(axi_arready),
        .m_axi_rdata(axi_rdata),
        .m_axi_rresp(axi_rresp),
        .m_axi_rvalid(axi_rvalid),
        .m_axi_rready(axi_rready)
    );

    axi_ddr3_adapter u_dma_adapter (
        .aclk(clk),
        .aresetn(resetn),
        .s_axi_awaddr(axi_awaddr),
        .s_axi_awvalid(axi_awvalid),
        .s_axi_awready(axi_awready),
        .s_axi_wdata(axi_wdata),
        .s_axi_wstrb(axi_wstrb),
        .s_axi_wvalid(axi_wvalid),
        .s_axi_wready(axi_wready),
        .s_axi_bresp(axi_bresp),
        .s_axi_bvalid(axi_bvalid),
        .s_axi_bready(axi_bready),
        .s_axi_araddr(axi_araddr),
        .s_axi_arvalid(axi_arvalid),
        .s_axi_arready(axi_arready),
        .s_axi_rdata(axi_rdata),
        .s_axi_rresp(axi_rresp),
        .s_axi_rvalid(axi_rvalid),
        .s_axi_rready(axi_rready),
        .ui_clk(ui_clk),
        .ui_clk_sync_rst(ui_reset),
        .p_valid(p_valid),
        .p_ready(p_ready),
        .p_write(p_write),
        .p_line(p_line),
        .p_wdata(p_wdata),
        .p_wmask(p_wmask),
        .p_rsp_valid(rsp_valid),
        .p_wr_done(wr_done),
        .p_rsp_data(rsp_data)
    );

    ddr3_arbiter #(
        .NPORTS(1),
        .MAX_RD(16)
    ) u_arbiter (
        .clk(ui_clk),
        .rst(ui_reset),
        .calib_done(calib_done),
        .req_valid(p_valid),
        .req_ready(p_ready),
        .req_write(p_write),
        .req_line(p_line),
        .req_wdata(p_wdata),
        .req_wmask(p_wmask),
        .rsp_valid(rsp_valid),
        .wr_done(wr_done),
        .rsp_data(rsp_data),
        .app_addr(app_addr),
        .app_cmd(app_cmd),
        .app_en(app_en),
        .app_wdf_data(app_wdf_data),
        .app_wdf_end(app_wdf_end),
        .app_wdf_mask(app_wdf_mask),
        .app_wdf_wren(app_wdf_wren),
        .app_rd_data(app_rd_data),
        .app_rd_data_valid(app_rd_data_valid),
        .app_rdy(app_rdy),
        .app_wdf_rdy(app_wdf_rdy)
    );

    task automatic apb_write(input [7:0] address, input [31:0] data);
        begin
            @(negedge clk);
            paddr = address;
            pwdata = data;
            pwrite = 1'b1;
            psel = 1'b1;
            penable = 1'b0;

            @(negedge clk);
            penable = 1'b1;
            @(posedge clk); // APB access handshake; PREADY is always high.

            @(negedge clk);
            psel = 1'b0;
            penable = 1'b0;
            pwrite = 1'b0;
        end
    endtask

    task automatic apb_read(input [7:0] address, output [31:0] data);
        begin
            @(negedge clk);
            paddr = address;
            pwrite = 1'b0;
            psel = 1'b1;
            penable = 1'b0;

            @(negedge clk);
            penable = 1'b1;
            #1 data = prdata;

            @(negedge clk);
            psel = 1'b0;
            penable = 1'b0;
        end
    endtask

    initial begin
        $display("=== DDR3-to-4x4-accelerator DMA integration test ===");

        repeat (8) @(negedge clk);
        resetn = 1'b1;

        wait (calib_done === 1'b1);
        repeat (2) @(negedge clk);

        // Matrix A is a Q4.4 identity matrix (diagonal = 1.0).
        // Matrix B contains the byte values 1..16 in row-major order.
        // The model's line index is app_addr[27:3], after the DDR3 base is
        // removed by the AXI adapter's 256 MiB address-window mapping.
        for (i = 0; i < 16; i = i + 1) begin
            u_mig.mem_data[0][i*8 +: 8] =
                ((i / 4) == (i % 4)) ? 8'h10 : 8'h00;
            u_mig.mem_data[1][i*8 +: 8] = i + 1;
        end
        u_mig.mem_tag[0] = 25'd0;
        u_mig.mem_valid[0] = 1'b1;
        u_mig.mem_tag[1] = 25'd1;
        u_mig.mem_valid[1] = 1'b1;

        apb_write(8'h08, 32'h1000_0000); // A base
        apb_write(8'h0C, 32'h1000_0010); // B base
        apb_write(8'h10, 32'h1000_0020); // C base
        apb_write(8'h00, 32'h0000_0001); // Start DMA

        timeout_cycles = 0;
        while (u_dma.done !== 1'b1 && timeout_cycles < 20000) begin
            @(negedge clk);
            timeout_cycles = timeout_cycles + 1;
        end

        if (u_dma.done !== 1'b1) begin
            $display("FAIL: DMA did not finish before timeout");
            errors = errors + 1;
        end

        apb_read(8'h04, status_value);
        if (status_value[2:0] !== 3'b010) begin
            $display("FAIL: DMA status got %h, expected DONE with no error", status_value);
            errors = errors + 1;
        end

        // With A = identity(1.0), C equals B multiplied by 0x10.
        // Check each distinct result to catch byte ordering and lane errors.
        repeat (8) @(negedge clk);
        for (i = 0; i < 16; i = i + 1) begin
            if (u_mig.mem_data[2 + (i / 4)][(i % 4)*32 +: 32] !== (i + 1) * 16) begin
                $display("FAIL: output C[%0d] got %h expected %h",
                         i,
                         u_mig.mem_data[2 + (i / 4)][(i % 4)*32 +: 32],
                         (i + 1) * 16);
                errors = errors + 1;
            end
        end

        if (u_mig.error_count != 0) begin
            $display("FAIL: MIG model reported %0d errors", u_mig.error_count);
            errors = errors + u_mig.error_count;
        end

        if (errors == 0)
            $display("=== TEST PASSED: DDR3 input load, 4x4 MAC and DDR3 writeback ===");
        else
            $display("=== TEST FAILED: %0d errors ===", errors);

        $finish;
    end

    initial begin
        #5_000_000;
        $display("FATAL: global DMA test timeout");
        $finish;
    end

endmodule
