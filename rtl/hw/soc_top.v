`timescale 1ns / 1ps

// =========================================================================
// Module: soc_top
// Theory: The top-level wrapper that instantiates and connects all IPs.
// =========================================================================
module soc_top (
    input wire clk,
    input wire rstn,
    output wire uart_tx_out,

    // External MIG user interface. Board-specific MIG generation stays outside
    // this board-independent SoC module.
    input  wire         ddr_ui_clk,
    input  wire         ddr_ui_clk_sync_rst,
    input  wire         ddr_init_calib_complete,
    output wire [27:0]  ddr_app_addr,
    output wire [2:0]   ddr_app_cmd,
    output wire         ddr_app_en,
    output wire [127:0] ddr_app_wdf_data,
    output wire         ddr_app_wdf_end,
    output wire [15:0]  ddr_app_wdf_mask,
    output wire         ddr_app_wdf_wren,
    input  wire [127:0] ddr_app_rd_data,
    input  wire         ddr_app_rd_data_valid,
    input  wire         ddr_app_rdy,
    input  wire         ddr_app_wdf_rdy
);

    // =========================================================================
    // 1. CPU Master Wires
    // =========================================================================
    wire [31:0] cpu_awaddr;  wire cpu_awvalid; wire cpu_awready;
    wire [31:0] cpu_wdata;   wire [3:0] cpu_wstrb; wire cpu_wvalid; wire cpu_wready;
    wire [1:0]  cpu_bresp;   wire cpu_bvalid;  wire cpu_bready;
    wire [31:0] cpu_araddr;  wire cpu_arvalid; wire cpu_arready;
    wire [31:0] cpu_rdata;   wire [1:0] cpu_rresp; wire cpu_rvalid; wire cpu_rready;

    // =========================================================================
    // 2. BRAM Slave Wires (Memory)
    // =========================================================================
    wire [31:0] bram_awaddr; wire bram_awvalid; wire bram_awready;
    wire [31:0] bram_wdata;  wire [3:0] bram_wstrb; wire bram_wvalid; wire bram_wready;
    wire [1:0]  bram_bresp;  wire bram_bvalid;  wire bram_bready;
    wire [31:0] bram_araddr; wire bram_arvalid; wire bram_arready;
    wire [31:0] bram_rdata;  wire [1:0] bram_rresp; wire bram_rvalid; wire bram_rready;

    // =========================================================================
    // 3. Bridge Slave Wires (Peripherals/Accelerator)
    // =========================================================================
    wire [31:0] br_awaddr;   wire br_awvalid;   wire br_awready;
    wire [31:0] br_wdata;    wire [3:0] br_wstrb;   wire br_wvalid;   wire br_wready;
    wire [1:0]  br_bresp;    wire br_bvalid;    wire br_bready;
    wire [31:0] br_araddr;   wire br_arvalid;   wire br_arready;
    wire [31:0] br_rdata;    wire [1:0] br_rresp;   wire br_rvalid;   wire br_rready;

    // DDR3 AXI4-Lite slave response/handshake wires.
    wire ddr_awready, ddr_wready, ddr_arready;
    wire [1:0] ddr_bresp, ddr_rresp;
    wire ddr_bvalid, ddr_bready, ddr_rvalid, ddr_rready;
    wire [31:0] ddr_rdata;

    // CPU and accelerator DMA use independent adapter ports on the shared
    // DDR3 fabric. Both adapters cross from clk into MIG ui_clk.
    wire cpu_ddr_p_valid, cpu_ddr_p_ready, cpu_ddr_p_write;
    wire [23:0] cpu_ddr_p_line;
    wire [127:0] cpu_ddr_p_wdata;
    wire [15:0] cpu_ddr_p_wmask;

    wire dma_ddr_p_valid, dma_ddr_p_ready, dma_ddr_p_write;
    wire [23:0] dma_ddr_p_line;
    wire [127:0] dma_ddr_p_wdata;
    wire [15:0] dma_ddr_p_wmask;

    wire [127:0] ddr_rsp_data;
    wire [1:0] ddr_req_ready, ddr_rsp_valid, ddr_wr_done;

    // DMA's AXI4-Lite master bus.
    wire [31:0] dma_axi_awaddr, dma_axi_wdata, dma_axi_araddr, dma_axi_rdata;
    wire [3:0] dma_axi_wstrb;
    wire [1:0] dma_axi_bresp, dma_axi_rresp;
    wire dma_axi_awvalid, dma_axi_awready;
    wire dma_axi_wvalid, dma_axi_wready;
    wire dma_axi_bvalid, dma_axi_bready;
    wire dma_axi_arvalid, dma_axi_arready;
    wire dma_axi_rvalid, dma_axi_rready;

    // Streaming load/readback connection to the active 4x4 MAC accelerator.
    wire dma_accel_a_we, dma_accel_b_we, dma_accel_start;
    wire [3:0] dma_accel_a_addr, dma_accel_b_addr, dma_accel_c_addr;
    wire [7:0] dma_accel_a_data, dma_accel_b_data;
    wire [31:0] dma_accel_c_data;
    wire dma_accel_done, dma_accel_busy;

    // =========================================================================
    // 4. THE TRAFFIC COP (Address Decoder & Interconnect)
    // =========================================================================
    
    // Step A: Decode the top address nibble:
    // 0x0... -> on-chip BRAM, 0x1... -> external DDR3,
    // 0x4... / 0x5... -> APB peripheral bridge.
    wire aw_is_bram   = (cpu_awaddr[31:28] == 4'h0);
    wire aw_is_ddr    = (cpu_awaddr[31:28] == 4'h1);
    wire aw_is_bridge = (cpu_awaddr[31:28] == 4'h4) || (cpu_awaddr[31:28] == 4'h5);

    wire ar_is_bram   = (cpu_araddr[31:28] == 4'h0);
    wire ar_is_ddr    = (cpu_araddr[31:28] == 4'h1);
    wire ar_is_bridge = (cpu_araddr[31:28] == 4'h4) || (cpu_araddr[31:28] == 4'h5);

    // Step B: Route CPU Outputs to Slaves based on Zip Code
    // Write Channels (AW & W)
    assign bram_awaddr  = cpu_awaddr;
    assign bram_awvalid = cpu_awvalid & aw_is_bram; // Only VALID to BRAM if address matches
    assign br_awaddr    = cpu_awaddr;
    assign br_awvalid   = cpu_awvalid & aw_is_bridge;
    
    assign bram_wdata   = cpu_wdata;
    assign bram_wstrb   = cpu_wstrb;
    assign bram_wvalid  = cpu_wvalid & aw_is_bram;
    assign br_wdata     = cpu_wdata;
    assign br_wstrb     = cpu_wstrb;
    assign br_wvalid    = cpu_wvalid & aw_is_bridge;

    // Read Channel (AR)
    assign bram_araddr  = cpu_araddr;
    assign bram_arvalid = cpu_arvalid & ar_is_bram;
    assign br_araddr    = cpu_araddr;
    assign br_arvalid   = cpu_arvalid & ar_is_bridge;

    // Step C: Route selected memory/peripheral responses back to the CPU.
    assign cpu_awready = aw_is_bram ? bram_awready :
                         (aw_is_ddr ? ddr_awready :
                         (aw_is_bridge ? br_awready : 1'b1));
    assign cpu_wready  = aw_is_bram ? bram_wready :
                         (aw_is_ddr ? ddr_wready :
                         (aw_is_bridge ? br_wready : 1'b1));

    // Only one target is selected for each CPU transaction.
    assign cpu_bvalid  = bram_bvalid | ddr_bvalid | br_bvalid;
    assign cpu_bresp   = bram_bvalid ? bram_bresp :
                         (ddr_bvalid ? ddr_bresp : br_bresp);
    assign bram_bready = cpu_bready;
    assign ddr_bready  = cpu_bready;
    assign br_bready   = cpu_bready;

    assign cpu_arready = ar_is_bram ? bram_arready :
                         (ar_is_ddr ? ddr_arready :
                         (ar_is_bridge ? br_arready : 1'b1));

    assign cpu_rvalid  = bram_rvalid | ddr_rvalid | br_rvalid;
    assign cpu_rdata   = bram_rvalid ? bram_rdata :
                         (ddr_rvalid ? ddr_rdata : br_rdata);
    assign cpu_rresp   = bram_rvalid ? bram_rresp :
                         (ddr_rvalid ? ddr_rresp : br_rresp);
    assign bram_rready = cpu_rready;
    assign ddr_rready  = cpu_rready;
    assign br_rready   = cpu_rready;


    // =========================================================================
    // 5. Instantiations
    // =========================================================================
    
// The CPU
    picorv32_axi #(
        .ENABLE_COUNTERS(1), 
        .PROGADDR_RESET(32'h00000000) // FIXED: Correct parameter name for boot address
    ) cpu (
        .clk(clk), .resetn(rstn),
        .mem_axi_awaddr(cpu_awaddr), .mem_axi_awvalid(cpu_awvalid), .mem_axi_awready(cpu_awready),
        .mem_axi_wdata(cpu_wdata),   .mem_axi_wstrb(cpu_wstrb),     .mem_axi_wvalid(cpu_wvalid), .mem_axi_wready(cpu_wready),
        
        // FIXED: Removed .mem_axi_bresp(cpu_bresp) because PicoRV32 drops it to save space
        .mem_axi_bvalid(cpu_bvalid),   .mem_axi_bready(cpu_bready), 
        
        .mem_axi_araddr(cpu_araddr), .mem_axi_arvalid(cpu_arvalid), .mem_axi_arready(cpu_arready),
        
        // FIXED: Removed .mem_axi_rresp(cpu_rresp) for the same reason
        .mem_axi_rdata(cpu_rdata),     .mem_axi_rvalid(cpu_rvalid), .mem_axi_rready(cpu_rready) 
    );

    // CPU access to the external DDR3 window (0x1000_0000-0x1FFF_FFFF).
    axi_ddr3_adapter #(.DDR3_BASE(32'h1000_0000)) cpu_ddr_adapter (
        .aclk(clk), .aresetn(rstn),
        .s_axi_awaddr(cpu_awaddr), .s_axi_awvalid(cpu_awvalid & aw_is_ddr),
        .s_axi_awready(ddr_awready),
        .s_axi_wdata(cpu_wdata), .s_axi_wstrb(cpu_wstrb),
        .s_axi_wvalid(cpu_wvalid & aw_is_ddr), .s_axi_wready(ddr_wready),
        .s_axi_bresp(ddr_bresp), .s_axi_bvalid(ddr_bvalid),
        .s_axi_bready(ddr_bready),
        .s_axi_araddr(cpu_araddr), .s_axi_arvalid(cpu_arvalid & ar_is_ddr),
        .s_axi_arready(ddr_arready),
        .s_axi_rdata(ddr_rdata), .s_axi_rresp(ddr_rresp),
        .s_axi_rvalid(ddr_rvalid), .s_axi_rready(ddr_rready),
        .ui_clk(ddr_ui_clk), .ui_clk_sync_rst(ddr_ui_clk_sync_rst),
        .p_valid(cpu_ddr_p_valid), .p_ready(cpu_ddr_p_ready),
        .p_write(cpu_ddr_p_write), .p_line(cpu_ddr_p_line),
        .p_wdata(cpu_ddr_p_wdata), .p_wmask(cpu_ddr_p_wmask),
        .p_rsp_valid(ddr_rsp_valid[0]), .p_wr_done(ddr_wr_done[0]),
        .p_rsp_data(ddr_rsp_data)
    );

    // The DMA has its own AXI-to-DDR3 adapter, attached to arbiter port 1.
    axi_ddr3_adapter #(.DDR3_BASE(32'h1000_0000)) dma_ddr_adapter (
        .aclk(clk), .aresetn(rstn),
        .s_axi_awaddr(dma_axi_awaddr), .s_axi_awvalid(dma_axi_awvalid),
        .s_axi_awready(dma_axi_awready),
        .s_axi_wdata(dma_axi_wdata), .s_axi_wstrb(dma_axi_wstrb),
        .s_axi_wvalid(dma_axi_wvalid), .s_axi_wready(dma_axi_wready),
        .s_axi_bresp(dma_axi_bresp), .s_axi_bvalid(dma_axi_bvalid),
        .s_axi_bready(dma_axi_bready),
        .s_axi_araddr(dma_axi_araddr), .s_axi_arvalid(dma_axi_arvalid),
        .s_axi_arready(dma_axi_arready),
        .s_axi_rdata(dma_axi_rdata), .s_axi_rresp(dma_axi_rresp),
        .s_axi_rvalid(dma_axi_rvalid), .s_axi_rready(dma_axi_rready),
        .ui_clk(ddr_ui_clk), .ui_clk_sync_rst(ddr_ui_clk_sync_rst),
        .p_valid(dma_ddr_p_valid), .p_ready(dma_ddr_p_ready),
        .p_write(dma_ddr_p_write), .p_line(dma_ddr_p_line),
        .p_wdata(dma_ddr_p_wdata), .p_wmask(dma_ddr_p_wmask),
        .p_rsp_valid(ddr_rsp_valid[1]), .p_wr_done(ddr_wr_done[1]),
        .p_rsp_data(ddr_rsp_data)
    );
    assign dma_ddr_p_ready = ddr_req_ready[1];

    // Shared DDR3 request fabric: CPU on port 0, matrix DMA on port 1.
    ddr3_arbiter #(.NPORTS(2), .MAX_RD(32)) ddr_fabric (
        .clk(ddr_ui_clk), .rst(ddr_ui_clk_sync_rst),
        .calib_done(ddr_init_calib_complete),
        .req_valid({dma_ddr_p_valid, cpu_ddr_p_valid}),
        .req_ready(ddr_req_ready),
        .req_write({dma_ddr_p_write, cpu_ddr_p_write}),
        .req_line({dma_ddr_p_line, cpu_ddr_p_line}),
        .req_wdata({dma_ddr_p_wdata, cpu_ddr_p_wdata}),
        .req_wmask({dma_ddr_p_wmask, cpu_ddr_p_wmask}),
        .rsp_valid(ddr_rsp_valid), .wr_done(ddr_wr_done),
        .rsp_data(ddr_rsp_data),
        .app_addr(ddr_app_addr), .app_cmd(ddr_app_cmd), .app_en(ddr_app_en),
        .app_wdf_data(ddr_app_wdf_data), .app_wdf_end(ddr_app_wdf_end),
        .app_wdf_mask(ddr_app_wdf_mask), .app_wdf_wren(ddr_app_wdf_wren),
        .app_rd_data(ddr_app_rd_data), .app_rd_data_valid(ddr_app_rd_data_valid),
        .app_rdy(ddr_app_rdy), .app_wdf_rdy(ddr_app_wdf_rdy)
    );
    assign cpu_ddr_p_ready = ddr_req_ready[0];

    // The BRAM (Memory)
    axi_bram #(.RAM_SIZE(8192), .INIT_FILE("rtl/sw/firmware.hex")) mem (
        .s_axi_aclk(clk), .s_axi_aresetn(rstn),
        .s_axi_awaddr(bram_awaddr), .s_axi_awvalid(bram_awvalid), .s_axi_awready(bram_awready),
        .s_axi_wdata(bram_wdata),   .s_axi_wstrb(bram_wstrb),     .s_axi_wvalid(bram_wvalid), .s_axi_wready(bram_wready),
        .s_axi_bresp(bram_bresp),   .s_axi_bvalid(bram_bvalid),   .s_axi_bready(bram_bready),
        .s_axi_araddr(bram_araddr), .s_axi_arvalid(bram_arvalid), .s_axi_arready(bram_arready),
        .s_axi_rdata(bram_rdata),   .s_axi_rresp(bram_rresp),     .s_axi_rvalid(bram_rvalid), .s_axi_rready(bram_rready)
    );

    // The Bridge & Accelerator (Tied together internally)
    wire [31:0] apb_paddr, apb_pwdata, apb_prdata;
    wire apb_psel, apb_penable, apb_pwrite, apb_pready;

    axi2apb_bridge bridge (
        .s_axi_aclk(clk), .s_axi_aresetn(rstn),
        .s_axi_awaddr(br_awaddr), .s_axi_awvalid(br_awvalid), .s_axi_awready(br_awready),
        .s_axi_wdata(br_wdata),   .s_axi_wvalid(br_wvalid),   .s_axi_wready(br_wready),
        .s_axi_bresp(br_bresp),   .s_axi_bvalid(br_bvalid),   .s_axi_bready(br_bready),
        .s_axi_araddr(br_araddr), .s_axi_arvalid(br_arvalid), .s_axi_arready(br_arready),
        .s_axi_rdata(br_rdata),   .s_axi_rresp(br_rresp),     .s_axi_rvalid(br_rvalid), .s_axi_rready(br_rready),
        
        .m_apb_paddr(apb_paddr), .m_apb_psel(apb_psel), .m_apb_penable(apb_penable),
        .m_apb_pwrite(apb_pwrite), .m_apb_pwdata(apb_pwdata), .m_apb_pready(apb_pready), .m_apb_prdata(apb_prdata)
    );

    // -----------------------------------------------------------
    // NEW: APB Address Decoder & Multiplexer
    // -----------------------------------------------------------
    wire sel_ml_accel = apb_psel & (apb_paddr[11:8] == 4'h0);
    wire sel_uart     = apb_psel & (apb_paddr[11:8] == 4'h1);
    wire sel_ml_dma   = apb_psel & (apb_paddr[11:8] == 4'h2);

    wire [31:0] prdata_ml_accel;
    wire [31:0] prdata_uart;
    wire [31:0] prdata_ml_dma;

    wire pready_ml_accel;
    wire pready_uart;
    wire pready_ml_dma;

    // APB read-data and ready mux for the accelerator, UART and DMA.
    assign apb_prdata = sel_uart ? prdata_uart :
                        (sel_ml_dma ? prdata_ml_dma : prdata_ml_accel);
    assign apb_pready = sel_uart ? pready_uart :
                        (sel_ml_dma ? pready_ml_dma : pready_ml_accel);

    // -----------------------------------------------------------
    // Peripheral Instantiations
    // -----------------------------------------------------------
    
    // The ML Accelerator
    ml_accelerator ml_accel_inst (
        .pclk    (clk), 
        .presetn (rstn),
        .paddr   (apb_paddr[7:0]), 
        .psel    (sel_ml_accel),  
        .penable (apb_penable),
        .pwrite  (apb_pwrite), 
        .pwdata  (apb_pwdata), 
        .prdata  (prdata_ml_accel),
        .pready  (pready_ml_accel),
        .dma_a_we(dma_accel_a_we),
        .dma_a_addr(dma_accel_a_addr),
        .dma_a_data(dma_accel_a_data),
        .dma_b_we(dma_accel_b_we),
        .dma_b_addr(dma_accel_b_addr),
        .dma_b_data(dma_accel_b_data),
        .dma_start(dma_accel_start),
        .dma_done(dma_accel_done),
        .dma_busy(dma_accel_busy),
        .dma_c_addr(dma_accel_c_addr),
        .dma_c_data(dma_accel_c_data)
    );

    // DDR3 matrix DMA control and data mover (APB region 0x2).
    ml_ddr3_dma matrix_dma (
        .pclk(clk), .presetn(rstn),
        .paddr(apb_paddr[7:0]), .psel(sel_ml_dma),
        .penable(apb_penable), .pwrite(apb_pwrite), .pwdata(apb_pwdata),
        .prdata(prdata_ml_dma), .pready(pready_ml_dma),

        .accel_a_we(dma_accel_a_we),
        .accel_a_addr(dma_accel_a_addr),
        .accel_a_data(dma_accel_a_data),
        .accel_b_we(dma_accel_b_we),
        .accel_b_addr(dma_accel_b_addr),
        .accel_b_data(dma_accel_b_data),
        .accel_start(dma_accel_start),
        .accel_done(dma_accel_done),
        .accel_c_addr(dma_accel_c_addr),
        .accel_c_data(dma_accel_c_data),

        .m_axi_awaddr(dma_axi_awaddr), .m_axi_awvalid(dma_axi_awvalid),
        .m_axi_awready(dma_axi_awready),
        .m_axi_wdata(dma_axi_wdata), .m_axi_wstrb(dma_axi_wstrb),
        .m_axi_wvalid(dma_axi_wvalid), .m_axi_wready(dma_axi_wready),
        .m_axi_bresp(dma_axi_bresp), .m_axi_bvalid(dma_axi_bvalid),
        .m_axi_bready(dma_axi_bready),
        .m_axi_araddr(dma_axi_araddr), .m_axi_arvalid(dma_axi_arvalid),
        .m_axi_arready(dma_axi_arready),
        .m_axi_rdata(dma_axi_rdata), .m_axi_rresp(dma_axi_rresp),
        .m_axi_rvalid(dma_axi_rvalid), .m_axi_rready(dma_axi_rready)
    );

    // The UART
    apb_uart apb_uart_inst (
        .pclk    (clk),
        .presetn (rstn),
        .paddr   (apb_paddr[11:0]),
        .psel    (sel_uart),
        .penable (apb_penable),
        .pwrite  (apb_pwrite),
        .pwdata  (apb_pwdata),
        .prdata  (prdata_uart),
        .pready  (pready_uart),   // <--- PLUGGED BACK IN!
        .tx_line (uart_tx_out) 
    );
endmodule
