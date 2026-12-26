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

    // CPU adapter is arbiter port 0. Port 1 is reserved for the accelerator
    // DMA that will be added after the CPU memory path is verified.
    wire cpu_ddr_p_valid, cpu_ddr_p_ready, cpu_ddr_p_write;
    wire [23:0] cpu_ddr_p_line;
    wire [127:0] cpu_ddr_p_wdata, ddr_rsp_data;
    wire [15:0] cpu_ddr_p_wmask;
    wire [1:0] ddr_req_ready, ddr_rsp_valid;

    // =========================================================================
    // 4. THE TRAFFIC COP (Address Decoder & Interconnect)
    // =========================================================================
    
    // Step A: Look at the top 4 bits (the "Zip Code") of the address
    // 0x0... goes to BRAM. 0x4... or 0x5... goes to Bridge.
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

    // Step C: Route Slave Outputs back to CPU (The MUXes)
    // If BRAM is talking, connect BRAM. If Bridge is talking, connect Bridge.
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
        .p_rsp_valid(ddr_rsp_valid[0]), .p_rsp_data(ddr_rsp_data)
    );

    // Shared DDR3 request fabric. Port 0 carries CPU traffic; port 1 remains
    // inactive until an accelerator DMA master is added.
    ddr3_arbiter #(.NPORTS(2), .MAX_RD(32)) ddr_fabric (
        .clk(ddr_ui_clk), .rst(ddr_ui_clk_sync_rst),
        .calib_done(ddr_init_calib_complete),
        .req_valid({1'b0, cpu_ddr_p_valid}),
        .req_ready(ddr_req_ready),
        .req_write({1'b0, cpu_ddr_p_write}),
        .req_line({24'd0, cpu_ddr_p_line}),
        .req_wdata({128'd0, cpu_ddr_p_wdata}),
        .req_wmask({16'hFFFF, cpu_ddr_p_wmask}),
        .rsp_valid(ddr_rsp_valid), .rsp_data(ddr_rsp_data),
        .app_addr(ddr_app_addr), .app_cmd(ddr_app_cmd), .app_en(ddr_app_en),
        .app_wdf_data(ddr_app_wdf_data), .app_wdf_end(ddr_app_wdf_end),
        .app_wdf_mask(ddr_app_wdf_mask), .app_wdf_wren(ddr_app_wdf_wren),
        .app_rd_data(ddr_app_rd_data), .app_rd_data_valid(ddr_app_rd_data_valid),
        .app_rdy(ddr_app_rdy), .app_wdf_rdy(ddr_app_wdf_rdy)
    );
    assign cpu_ddr_p_ready = ddr_req_ready[0];

    // The BRAM (Memory)
    axi_bram #(.RAM_SIZE(8192), .INIT_FILE("firmware.hex")) mem (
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
    
    wire [31:0] prdata_ml_accel;
    wire [31:0] prdata_uart;
    
    wire pready_ml_accel;
    wire pready_uart;
    
    // Mux both the Data AND the Ready signals back to the CPU!
    assign apb_prdata = sel_uart ? prdata_uart : prdata_ml_accel;
    assign apb_pready = sel_uart ? pready_uart : pready_ml_accel;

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
        .pready  (pready_ml_accel) // <--- PLUGGED BACK IN!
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
