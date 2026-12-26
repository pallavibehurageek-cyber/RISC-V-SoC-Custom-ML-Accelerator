\`timescale 1ps / 1ps
\`ifndef DDR3_ARB_TB_SEED
\`define DDR3_ARB_TB_SEED 1
\`endif

module tb_ddr3_arbiter;

    wire         ui_clk;
    wire         ui_rst;
    wire         calib_done;

    reg  [1:0]   req_valid = 2'b00;
    wire [1:0]   req_ready;
    reg  [1:0]   req_write = 2'b00;
    reg  [47:0]  req_line = 48'd0;
    reg  [255:0] req_wdata = 256'd0;
    reg  [31:0]  req_wmask = 32'hFFFF_FFFF;

    wire [1:0]   rsp_valid;
    wire [127:0] rsp_data;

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

    integer errors = 0;
    integer expected_count_0 = 0;
    integer expected_count_1 = 0;
    integer response_count_0 = 0;
    integer response_count_1 = 0;
    integer accepted_count_0 = 0;
    integer accepted_count_1 = 0;
    integer timeout_count = 0;

    reg [127:0] expected_0 [0:255];
    reg [127:0] expected_1 [0:255];

    mig_ui_model #(
        .SEED(\`DDR3_ARB_TB_SEED),
        .RDY_PCT(72),
        .WDF_PCT(78),
        .LAT_MIN(10),
        .LAT_RAND(18)
    ) u_mig_model (
        .ui_clk(ui_clk),
        .ui_clk_sync_rst(ui_rst),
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

    ddr3_arbiter #(
        .NPORTS(2),
        .MAX_RD(32)
    ) dut (
        .clk(ui_clk),
        .rst(ui_rst),
        .calib_done(calib_done),
        .req_valid(req_valid),
        .req_ready(req_ready),
        .req_write(req_write),
        .req_line(req_line),
        .req_wdata(req_wdata),
        .req_wmask(req_wmask),
        .rsp_valid(rsp_valid),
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

    function [127:0] payload_for(input integer port_id, input integer index);
        begin
            payload_for = {
                (32'hA100_0000 | port_id),
                (32'hB200_0000 | index),
                (32'hC300_0000 + index),
                (32'hD400_0000 | port_id)
            };
        end
    endfunction

    // Drive one request and hold it until the arbiter accepts it.
    task automatic send_request(
        input integer port_id,
        input bit write_req,
        input [23:0] line_addr,
        input [127:0] write_data,
        input [15:0] byte_mask
    );
        begin
            @(negedge ui_clk);
            req_valid[port_id] = 1'b1;
            req_write[port_id] = write_req;
            req_line[port_id*24 +: 24] = line_addr;
            req_wdata[port_id*128 +: 128] = write_data;
            req_wmask[port_id*16 +: 16] = byte_mask;

            do begin
                @(posedge ui_clk);
            end while (req_ready[port_id] !== 1'b1);

            if (port_id == 0)
                accepted_count_0 = accepted_count_0 + 1;
            else
                accepted_count_1 = accepted_count_1 + 1;

            @(negedge ui_clk);
            req_valid[port_id] = 1'b0;
        end
    endtask

    task automatic issue_write(
        input integer port_id,
        input [23:0] line_addr,
        input [127:0] write_data,
        input [15:0] byte_mask
    );
        begin
            send_request(port_id, 1'b1, line_addr, write_data, byte_mask);
        end
    endtask

    task automatic issue_read(
        input integer port_id,
        input [23:0] line_addr,
        input [127:0] expected_data
    );
        begin
            send_request(port_id, 1'b0, line_addr, 128'd0, 16'hFFFF);
            if (port_id == 0) begin
                expected_0[expected_count_0] = expected_data;
                expected_count_0 = expected_count_0 + 1;
            end else begin
                expected_1[expected_count_1] = expected_data;
                expected_count_1 = expected_count_1 + 1;
            end
        end
    endtask

    // Responses have no ready/valid backpressure: every response is checked
    // in the cycle after the arbiter registers rsp_valid and rsp_data.
    always @(posedge ui_clk) begin
        if (!ui_rst) begin
            if (rsp_valid[0]) begin
                if (response_count_0 >= expected_count_0) begin
                    $display("%t ERROR: unexpected response on port 0", $time);
                    errors = errors + 1;
                end else if (rsp_data !== expected_0[response_count_0]) begin
                    $display("%t ERROR: port 0 response %0d got %032h expected %032h",
                             $time, response_count_0, rsp_data,
                             expected_0[response_count_0]);
                    errors = errors + 1;
                end
                response_count_0 = response_count_0 + 1;
            end

            if (rsp_valid[1]) begin
                if (response_count_1 >= expected_count_1) begin
                    $display("%t ERROR: unexpected response on port 1", $time);
                    errors = errors + 1;
                end else if (rsp_data !== expected_1[response_count_1]) begin
                    $display("%t ERROR: port 1 response %0d got %032h expected %032h",
                             $time, response_count_1, rsp_data,
                             expected_1[response_count_1]);
                    errors = errors + 1;
                end
                response_count_1 = response_count_1 + 1;
            end
        end
    end

    integer i;
    reg [127:0] base_value;
    reg [127:0] update_value;
    reg [127:0] updated_expected;

    initial begin
        $display("=== DDR3 arbiter verification: seed %0d ===", \`DDR3_ARB_TB_SEED);
        wait (calib_done === 1'b1);
        repeat (4) @(posedge ui_clk);

        // 1. Simultaneous writes from both request masters.
        base_value = payload_for(0, 0);
        update_value = payload_for(1, 0);
        fork
            issue_write(0, 24'h000100, base_value, 16'h0000);
            issue_write(1, 24'h000200, update_value, 16'h0000);
        join

        // 2. Simultaneous reads verify response-tag routing to both ports.
        fork
            issue_read(0, 24'h000100, base_value);
            issue_read(1, 24'h000200, update_value);
        join

        // 3. Partial-byte write: update bytes 0 and 5 only.
        update_value = 128'hFFEEDDCC_BBAA9988_77665544_33221100;
        updated_expected = base_value;
        updated_expected[7:0]   = update_value[7:0];
        updated_expected[47:40] = update_value[47:40];
        issue_write(0, 24'h000100, update_value, 16'hFFDE);
        issue_read(0, 24'h000100, updated_expected);

        // 4. Fill independent regions, then read them concurrently.
        for (i = 0; i < 12; i = i + 1) begin
            fork
                issue_write(0, 24'h001000 + i, payload_for(0, i+1), 16'h0000);
                issue_write(1, 24'h002000 + i, payload_for(1, i+1), 16'h0000);
            join
        end

        fork
            begin : PORT0_READS
                integer k;
                for (k = 0; k < 12; k = k + 1)
                    issue_read(0, 24'h001000 + k, payload_for(0, k+1));
            end
            begin : PORT1_READS
                integer k;
                for (k = 0; k < 12; k = k + 1)
                    issue_read(1, 24'h002000 + k, payload_for(1, k+1));
            end
        join

        // 5. More than one full burst of reads from both ports. New reads
        // must be throttled at MAX_RD and resume as responses release credits.
        fork
            begin : PORT0_BURST
                integer k;
                for (k = 0; k < 24; k = k + 1)
                    issue_read(0, 24'h001000 + (k % 12), payload_for(0, (k % 12)+1));
            end
            begin : PORT1_BURST
                integer k;
                for (k = 0; k < 24; k = k + 1)
                    issue_read(1, 24'h002000 + (k % 12), payload_for(1, (k % 12)+1));
            end
        join

        // Wait for all routed read responses.
        begin : WAIT_FOR_RESPONSES
            timeout_count = 0;
            while ((response_count_0 < expected_count_0) ||
                   (response_count_1 < expected_count_1)) begin
                @(posedge ui_clk);
                timeout_count = timeout_count + 1;
                if (timeout_count > 10000) begin
                    $display("FAIL: timed out waiting for read responses (p0 %0d/%0d, p1 %0d/%0d)",
                             response_count_0, expected_count_0,
                             response_count_1, expected_count_1);
                    errors = errors + 1;
                    disable WAIT_FOR_RESPONSES;
                end
            end
        end

        repeat (5) @(posedge ui_clk);

        if (u_mig_model.error_count != 0) begin
            $display("ERROR: MIG model reported %0d errors", u_mig_model.error_count);
            errors = errors + u_mig_model.error_count;
        end

        if ((response_count_0 != expected_count_0) ||
            (response_count_1 != expected_count_1)) begin
            $display("ERROR: response totals do not match expected totals");
            errors = errors + 1;
        end

        if ((accepted_count_0 == 0) || (accepted_count_1 == 0)) begin
            $display("ERROR: one of the request ports was never granted");
            errors = errors + 1;
        end

        if (errors == 0)
            $display("=== TEST PASSED: DDR3 arbiter, read routing, masks and backpressure ===");
        else
            $display("=== TEST FAILED: %0d errors ===", errors);

        $finish;
    end

    initial begin
        #1_000_000_000;
        $display("FATAL: global simulation timeout");
        $finish;
    end

endmodule
