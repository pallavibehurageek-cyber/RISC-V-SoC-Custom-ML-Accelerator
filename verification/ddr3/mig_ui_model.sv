`timescale 1ps / 1ps

// Behavioral model of the Xilinx MIG native application interface.
// This model is intended for RTL verification only; it is not synthesizable.
//
// It models:
//   * a ui_clk domain, reset release and delayed calibration completion;
//   * independently randomized app_rdy and app_wdf_rdy backpressure;
//   * write-data and write-command acceptance, including byte masks;
//   * a sparse 128-bit memory indexed by 16-byte line address;
//   * variable-latency, in-order read responses, matching MIG NORMAL ordering.

module mig_ui_model #(
    parameter integer SEED     = 1,
    parameter integer RDY_PCT  = 75,
    parameter integer WDF_PCT  = 80,
    parameter integer LAT_MIN  = 12,
    parameter integer LAT_RAND = 16
) (
    output reg          ui_clk = 1'b0,
    output reg          ui_clk_sync_rst = 1'b1,
    output reg          init_calib_complete = 1'b0,

    input  wire [27:0]  app_addr,
    input  wire [2:0]   app_cmd,
    input  wire         app_en,
    input  wire [127:0] app_wdf_data,
    input  wire         app_wdf_end,
    input  wire [15:0]  app_wdf_mask,
    input  wire         app_wdf_wren,
    output reg  [127:0] app_rd_data = 128'd0,
    output reg          app_rd_data_valid = 1'b0,
    output reg          app_rdy = 1'b0,
    output reg          app_wdf_rdy = 1'b0
);

    // 12 ns clock period, representative of a MIG user clock.
    always #6000 ui_clk = ~ui_clk;

    integer seed = SEED;
    integer cycle_count = 0;
    integer error_count = 0;

    // Small tagged memory for simulation portability. The tests exercise a
    // bounded working set; tags preserve distinct full line addresses.
    localparam integer MEM_DEPTH = 4096;
    reg [127:0] mem_data [0:MEM_DEPTH-1];
    reg [24:0]  mem_tag  [0:MEM_DEPTH-1];
    reg         mem_valid [0:MEM_DEPTH-1];
    integer mem_init_index;

    initial begin
        for (mem_init_index = 0; mem_init_index < MEM_DEPTH; mem_init_index = mem_init_index + 1) begin
            mem_data[mem_init_index] = 128'd0;
            mem_tag[mem_init_index] = 25'd0;
            mem_valid[mem_init_index] = 1'b0;
        end
    end

    // Write-data FIFO and pending write-command FIFO. The separate queues
    // allow the test model to accept the two MIG channels independently.
    reg [127:0] wq_data [0:63];
    reg [15:0]  wq_mask [0:63];
    integer wq_wr = 0;
    integer wq_rd = 0;

    integer pending_addr [0:63];
    integer pending_wr = 0;
    integer pending_rd = 0;

    // Read response queue. Responses are returned in command order.
    reg [127:0] read_data [0:255];
    integer     read_due  [0:255];
    integer     read_wr = 0;
    integer     read_rd = 0;
    integer     last_read_due = 0;

    integer write_count = 0;
    integer read_count = 0;
    integer latency;
    integer byte_index;
    reg [127:0] line_value;

    function [127:0] mem_get(input [24:0] line_addr);
        integer index;
        begin
            index = line_addr % MEM_DEPTH;
            if (mem_valid[index] && (mem_tag[index] == line_addr))
                mem_get = mem_data[index];
            else
                mem_get = 128'd0;
        end
    endfunction

    task apply_write(
        input [24:0] line_addr,
        input [127:0] write_data,
        input [15:0] byte_mask
    );
        integer b;
        integer index;
        reg [127:0] old_value;
        begin
            index = line_addr % MEM_DEPTH;
            old_value = mem_get(line_addr);
            for (b = 0; b < 16; b = b + 1) begin
                if (!byte_mask[b])
                    old_value[b*8 +: 8] = write_data[b*8 +: 8];
            end
            mem_data[index] = old_value;
            mem_tag[index] = line_addr;
            mem_valid[index] = 1'b1;
            write_count = write_count + 1;
        end
    endtask

    always @(posedge ui_clk) begin
        cycle_count = cycle_count + 1;

        if (cycle_count == 5)
            ui_clk_sync_rst <= 1'b0;
        if (cycle_count == 40)
            init_calib_complete <= 1'b1;

        app_rd_data_valid <= 1'b0;

        if (!ui_clk_sync_rst) begin
            // Capture write data when the write-data channel handshakes.
            if (app_wdf_wren && app_wdf_rdy) begin
                if (!app_wdf_end) begin
                    $display("%t MIG_MODEL ERROR: app_wdf_end must be asserted for this BL8 interface", $time);
                    error_count = error_count + 1;
                end
                wq_data[wq_wr % 64] = app_wdf_data;
                wq_mask[wq_wr % 64] = app_wdf_mask;
                wq_wr = wq_wr + 1;
            end

            // Capture a MIG command when the command channel handshakes.
            if (app_en && app_rdy) begin
                if (!init_calib_complete) begin
                    $display("%t MIG_MODEL ERROR: command issued before calibration completed", $time);
                    error_count = error_count + 1;
                end

                if (app_addr[2:0] != 3'b000) begin
                    $display("%t MIG_MODEL ERROR: app_addr[2:0] must be zero for 128-bit BL8 lines", $time);
                    error_count = error_count + 1;
                end

                case (app_cmd)
                    3'b000: begin
                        pending_addr[pending_wr % 64] = app_addr[27:3];
                        pending_wr = pending_wr + 1;
                    end

                    3'b001: begin
                        // Complete any earlier writes first, preserving
                        // read-after-write visibility in this model.
                        while ((pending_rd < pending_wr) && (wq_rd < wq_wr)) begin
                            apply_write(
                                pending_addr[pending_rd % 64],
                                wq_data[wq_rd % 64],
                                wq_mask[wq_rd % 64]
                            );
                            pending_rd = pending_rd + 1;
                            wq_rd = wq_rd + 1;
                        end

                        if (pending_rd != pending_wr) begin
                            $display("%t MIG_MODEL ERROR: read command encountered a write command without write data", $time);
                            error_count = error_count + 1;
                        end

                        latency = LAT_MIN +
                                  (($random(seed) & 32'h7fffffff) % LAT_RAND);
                        if ((cycle_count + latency) > last_read_due)
                            last_read_due = cycle_count + latency;
                        else
                            last_read_due = last_read_due + 1;

                        read_data[read_wr % 256] = mem_get(app_addr[27:3]);
                        read_due [read_wr % 256] = last_read_due;
                        read_wr = read_wr + 1;
                        read_count = read_count + 1;

                        if ((read_wr - read_rd) > 32) begin
                            $display("%t MIG_MODEL ERROR: more than 32 read responses outstanding", $time);
                            error_count = error_count + 1;
                        end
                    end

                    default: begin
                        $display("%t MIG_MODEL ERROR: unsupported MIG command %b", $time, app_cmd);
                        error_count = error_count + 1;
                    end
                endcase
            end

            // Complete writes whose data arrived after their command.
            while ((pending_rd < pending_wr) && (wq_rd < wq_wr)) begin
                apply_write(
                    pending_addr[pending_rd % 64],
                    wq_data[wq_rd % 64],
                    wq_mask[wq_rd % 64]
                );
                pending_rd = pending_rd + 1;
                wq_rd = wq_rd + 1;
            end

            if (((wq_wr - wq_rd) > 2) && (pending_rd == pending_wr)) begin
                $display("%t MIG_MODEL ERROR: write-data queue has data without matching commands", $time);
                error_count = error_count + 1;
            end

            // Return at most one response per ui_clk cycle, preserving order.
            if ((read_rd < read_wr) && (read_due[read_rd % 256] <= cycle_count)) begin
                app_rd_data       <= read_data[read_rd % 256];
                app_rd_data_valid <= 1'b1;
                read_rd = read_rd + 1;
            end

            // Random independent backpressure on the two MIG input channels.
            app_rdy     <= (($random(seed) & 32'h7fffffff) % 100) < RDY_PCT;
            app_wdf_rdy <= (($random(seed) & 32'h7fffffff) % 100) < WDF_PCT;
        end
    end

endmodule
