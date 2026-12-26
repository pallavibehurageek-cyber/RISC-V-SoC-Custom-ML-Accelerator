`timescale 1ns / 1ps

module tb_axi_ddr3_adapter;

    reg aclk = 1'b0;
    reg aresetn = 1'b0;

    always #5 aclk = ~aclk;

    wire ui_clk;
    wire ui_clk_sync_rst;
    wire init_calib_complete;

    wire [27:0]  app_addr;
    wire [2:0]   app_cmd;
    wire         app_en;
    wire [127:0] app_wdf_data;
    wire         app_wdf_end;
    wire [15:0]  app_wdf_mask;
    wire         app_wdf_wren;
    wire [127:0] app_rd_data;
    wire         app_rd_data_valid;
    wire         app_rdy;
    wire         app_wdf_rdy;

    reg  [31:0] s_axi_awaddr = 32'd0;
    reg         s_axi_awvalid = 1'b0;
    wire        s_axi_awready;

    reg  [31:0] s_axi_wdata = 32'd0;
    reg  [3:0]  s_axi_wstrb = 4'd0;
    reg         s_axi_wvalid = 1'b0;
    wire        s_axi_wready;

    wire [1:0]  s_axi_bresp;
    wire        s_axi_bvalid;
    reg         s_axi_bready = 1'b1;

    reg  [31:0] s_axi_araddr = 32'd0;
    reg         s_axi_arvalid = 1'b0;
    wire        s_axi_arready;

    wire [31:0] s_axi_rdata;
    wire [1:0]  s_axi_rresp;
    wire        s_axi_rvalid;
    reg         s_axi_rready = 1'b1;

    wire        p_valid;
    wire        p_ready;
    wire        p_write;
    wire [23:0] p_line;
    wire [127:0] p_wdata;
    wire [15:0] p_wmask;
    wire        p_rsp_valid;
    wire        p_wr_done;
    wire [127:0] p_rsp_data;

    wire [27:0] unused_addr;
    wire [2:0] unused_cmd;
    wire unused_en;
    wire [127:0] unused_wdata;
    wire unused_wdf_end;
    wire [15:0] unused_wmask;
    wire unused_wdf_wren;

    reg [31:0] expected_word;
    integer timeout_cycles;
    integer errors = 0;

    mig_ui_model #(
        .SEED(29),
        .RDY_PCT(67),
        .WDF_PCT(73),
        .LAT_MIN(8),
        .LAT_RAND(13)
    ) u_mig (
        .ui_clk(ui_clk),
        .ui_clk_sync_rst(ui_clk_sync_rst),
        .init_calib_complete(init_calib_complete),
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

    axi_ddr3_adapter #(
        .DDR3_BASE(32'h1000_0000)
    ) dut (
        .aclk(aclk),
        .aresetn(aresetn),
        .s_axi_awaddr(s_axi_awaddr),
        .s_axi_awvalid(s_axi_awvalid),
        .s_axi_awready(s_axi_awready),
        .s_axi_wdata(s_axi_wdata),
        .s_axi_wstrb(s_axi_wstrb),
        .s_axi_wvalid(s_axi_wvalid),
        .s_axi_wready(s_axi_wready),
        .s_axi_bresp(s_axi_bresp),
        .s_axi_bvalid(s_axi_bvalid),
        .s_axi_bready(s_axi_bready),
        .s_axi_araddr(s_axi_araddr),
        .s_axi_arvalid(s_axi_arvalid),
        .s_axi_arready(s_axi_arready),
        .s_axi_rdata(s_axi_rdata),
        .s_axi_rresp(s_axi_rresp),
        .s_axi_rvalid(s_axi_rvalid),
        .s_axi_rready(s_axi_rready),
        .ui_clk(ui_clk),
        .ui_clk_sync_rst(ui_clk_sync_rst),
        .p_valid(p_valid),
        .p_ready(p_ready),
        .p_write(p_write),
        .p_line(p_line),
        .p_wdata(p_wdata),
        .p_wmask(p_wmask),
        .p_rsp_valid(p_rsp_valid),
        .p_wr_done(p_wr_done),
        .p_rsp_data(p_rsp_data)
    );

    ddr3_arbiter #(
        .NPORTS(1),
        .MAX_RD(16)
    ) u_arbiter (
        .clk(ui_clk),
        .rst(ui_clk_sync_rst),
        .calib_done(init_calib_complete),
        .req_valid(p_valid),
        .req_ready(p_ready),
        .req_write(p_write),
        .req_line(p_line),
        .req_wdata(p_wdata),
        .req_wmask(p_wmask),
        .rsp_valid(p_rsp_valid),
        .wr_done(p_wr_done),
        .rsp_data(p_rsp_data),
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

    task automatic axi_write(
        input [31:0] address,
        input [31:0] data,
        input [3:0] strobe,
        input integer w_delay
    );
        begin
            // Accept AW first.
            @(negedge aclk);
            s_axi_awaddr = address;
            s_axi_awvalid = 1'b1;
            do @(posedge aclk); while (!s_axi_awready);
            @(negedge aclk);
            s_axi_awvalid = 1'b0;

            // Deliberately delay W to verify independent AXI write channels.
            repeat (w_delay) @(negedge aclk);
            s_axi_wdata = data;
            s_axi_wstrb = strobe;
            s_axi_wvalid = 1'b1;
            do @(posedge aclk); while (!s_axi_wready);
            @(negedge aclk);
            s_axi_wvalid = 1'b0;
            s_axi_wstrb = 4'd0;

            timeout_cycles = 0;
            while (s_axi_bvalid !== 1'b1) begin
                @(negedge aclk);
                timeout_cycles = timeout_cycles + 1;
                if (timeout_cycles > 2000) begin
                    $display("FAIL: AXI write response timeout at %h", address);
                    errors = errors + 1;
                    disable axi_write;
                end
            end

            if (s_axi_bresp !== 2'b00) begin
                $display("FAIL: AXI write response code %b at %h", s_axi_bresp, address);
                errors = errors + 1;
            end
            // BREADY is high; consume the response on the next active edge.
            @(posedge aclk);
        end
    endtask

    task automatic axi_read(
        input [31:0] address,
        input [31:0] expected
    );
        begin
            @(negedge aclk);
            s_axi_araddr = address;
            s_axi_arvalid = 1'b1;
            do @(posedge aclk); while (!s_axi_arready);
            @(negedge aclk);
            s_axi_arvalid = 1'b0;

            timeout_cycles = 0;
            while (s_axi_rvalid !== 1'b1) begin
                @(negedge aclk);
                timeout_cycles = timeout_cycles + 1;
                if (timeout_cycles > 2000) begin
                    $display("FAIL: AXI read response timeout at %h", address);
                    errors = errors + 1;
                    disable axi_read;
                end
            end

            if (s_axi_rresp !== 2'b00) begin
                $display("FAIL: AXI read response code %b at %h", s_axi_rresp, address);
                errors = errors + 1;
            end
            if (s_axi_rdata !== expected) begin
                $display("FAIL: read %h got %h expected %h",
                         address, s_axi_rdata, expected);
                errors = errors + 1;
            end
            // RREADY is high; consume the response on the next active edge.
            @(posedge aclk);
        end
    endtask

    initial begin
        $display("=== AXI4-Lite DDR3 adapter verification ===");

        repeat (8) @(negedge aclk);
        aresetn = 1'b1;

        wait (init_calib_complete === 1'b1);
        repeat (3) @(negedge aclk);

        // Full word write on word lane 2, with AW and W separated.
        axi_write(32'h1000_0008, 32'h89AB_CDEF, 4'hF, 3);
        axi_read (32'h1000_0008, 32'h89AB_CDEF);

        // Update only byte lane 1 of that word; preserve the other bytes.
        axi_write(32'h1000_0008, 32'h1122_3344, 4'b0010, 1);
        axi_read (32'h1000_0008, 32'h89AB_33EF);

        // A distinct 16-byte line and word lane 0.
        axi_write(32'h1000_0020, 32'h1357_9BDF, 4'hF, 0);
        axi_read (32'h1000_0020, 32'h1357_9BDF);

        repeat (10) @(negedge aclk);

        if (u_mig.error_count != 0) begin
            $display("ERROR: MIG model reported %0d protocol/model errors", u_mig.error_count);
            errors = errors + u_mig.error_count;
        end

        if (errors == 0)
            $display("=== TEST PASSED: AXI writes, reads, byte strobes and CDC ===");
        else
            $display("=== TEST FAILED: %0d errors ===", errors);

        $finish;
    end

    initial begin
        #2_000_000;
        $display("FATAL: adapter test global timeout");
        $finish;
    end

endmodule
