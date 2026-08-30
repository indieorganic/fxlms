
`timescale 1ns/1ps
`define FPGA
module fpga_top (
    //------------------------------------------------------------------
    // Board clock & reset
    //------------------------------------------------------------------

    input  logic        RESET_BTN_n,     // Active-LOW push-button reset


    //------------------------------------------------------------------
    // Board LEDs / GPIOs (expansion AHB peripherals)
    //------------------------------------------------------------------
    output  wire    [3:0]  LED
);

 wire        pl_clk;
 wire        pl_resetn;
 wire        dma_base_resetn;
 wire        dma_sw_reset;
 wire        replay_enable;
 wire        replay_busy;
 wire        replay_sample_valid;
 wire        coef_load;
 wire [9:0]  coef_load_addr;
 wire signed [23:0] coef_load_data;
 wire        dma_resetn;
 wire [39:0] ctrl_axi_awaddr;
 wire [2:0]  ctrl_axi_awprot;
 wire        ctrl_axi_awvalid;
 wire        ctrl_axi_awready;
 wire [31:0] ctrl_axi_wdata;
 wire [3:0]  ctrl_axi_wstrb;
 wire        ctrl_axi_wvalid;
 wire        ctrl_axi_wready;
 wire [1:0]  ctrl_axi_bresp;
 wire        ctrl_axi_bvalid;
 wire        ctrl_axi_bready;
 wire [39:0] ctrl_axi_araddr;
 wire [2:0]  ctrl_axi_arprot;
 wire        ctrl_axi_arvalid;
 wire        ctrl_axi_arready;
 wire [31:0] ctrl_axi_rdata;
 wire [1:0]  ctrl_axi_rresp;
 wire        ctrl_axi_rvalid;
 wire        ctrl_axi_rready;
 wire [31:0] scratch_reg;
 wire [63:0] dma_mm2s_tdata;
 wire [7:0]  dma_mm2s_tkeep;
 wire        dma_mm2s_tlast;
 wire        dma_mm2s_tvalid;
 wire        dma_mm2s_tready;
 wire [63:0] dma_s2mm_tdata;
 wire [7:0]  dma_s2mm_tkeep;
 wire        dma_s2mm_tlast;
 wire        dma_s2mm_tvalid;
 wire        dma_s2mm_tready;

 design_1 design_1_i (
   .M_AXIS_MM2S_tdata  (dma_mm2s_tdata),
   .M_AXIS_MM2S_tkeep  (dma_mm2s_tkeep),
   .M_AXIS_MM2S_tlast  (dma_mm2s_tlast),
   .M_AXIS_MM2S_tvalid (dma_mm2s_tvalid),
   .M_AXIS_MM2S_tready (dma_mm2s_tready),
   .M_AXI_CTRL_araddr  (ctrl_axi_araddr),
   .M_AXI_CTRL_arprot  (ctrl_axi_arprot),
   .M_AXI_CTRL_arready (ctrl_axi_arready),
   .M_AXI_CTRL_arvalid (ctrl_axi_arvalid),
   .M_AXI_CTRL_awaddr  (ctrl_axi_awaddr),
   .M_AXI_CTRL_awprot  (ctrl_axi_awprot),
   .M_AXI_CTRL_awready (ctrl_axi_awready),
   .M_AXI_CTRL_awvalid (ctrl_axi_awvalid),
   .M_AXI_CTRL_bready  (ctrl_axi_bready),
   .M_AXI_CTRL_bresp   (ctrl_axi_bresp),
   .M_AXI_CTRL_bvalid  (ctrl_axi_bvalid),
   .M_AXI_CTRL_rdata   (ctrl_axi_rdata),
   .M_AXI_CTRL_rready  (ctrl_axi_rready),
   .M_AXI_CTRL_rresp   (ctrl_axi_rresp),
   .M_AXI_CTRL_rvalid  (ctrl_axi_rvalid),
   .M_AXI_CTRL_wdata   (ctrl_axi_wdata),
   .M_AXI_CTRL_wready  (ctrl_axi_wready),
   .M_AXI_CTRL_wstrb   (ctrl_axi_wstrb),
   .M_AXI_CTRL_wvalid  (ctrl_axi_wvalid),
   .S_AXIS_S2MM_tdata  (dma_s2mm_tdata),
   .S_AXIS_S2MM_tkeep  (dma_s2mm_tkeep),
   .S_AXIS_S2MM_tlast  (dma_s2mm_tlast),
   .S_AXIS_S2MM_tvalid (dma_s2mm_tvalid),
   .S_AXIS_S2MM_tready (dma_s2mm_tready),
   .dma_base_resetn    (dma_base_resetn),
   .dma_resetn         (dma_resetn),
   .pl_clk             (pl_clk),
   .pl_resetn          (pl_resetn)
 );

 axi_control_regs phase2_control_regs_i (
   .s_axi_aclk    (pl_clk),
   .s_axi_aresetn (dma_base_resetn),
   .s_axi_awaddr  (ctrl_axi_awaddr),
   .s_axi_awprot  (ctrl_axi_awprot),
   .s_axi_awvalid (ctrl_axi_awvalid),
   .s_axi_awready (ctrl_axi_awready),
   .s_axi_wdata   (ctrl_axi_wdata),
   .s_axi_wstrb   (ctrl_axi_wstrb),
   .s_axi_wvalid  (ctrl_axi_wvalid),
   .s_axi_wready  (ctrl_axi_wready),
   .s_axi_bresp   (ctrl_axi_bresp),
   .s_axi_bvalid  (ctrl_axi_bvalid),
   .s_axi_bready  (ctrl_axi_bready),
   .s_axi_araddr  (ctrl_axi_araddr),
   .s_axi_arprot  (ctrl_axi_arprot),
   .s_axi_arvalid (ctrl_axi_arvalid),
   .s_axi_arready (ctrl_axi_arready),
   .s_axi_rdata   (ctrl_axi_rdata),
   .s_axi_rresp   (ctrl_axi_rresp),
   .s_axi_rvalid  (ctrl_axi_rvalid),
   .s_axi_rready  (ctrl_axi_rready),
   .scratch       (scratch_reg),
   .dma_sw_reset  (dma_sw_reset),
   .replay_enable (replay_enable),
   .replay_busy   (replay_busy),
   .replay_sample_valid (replay_sample_valid),
   .coef_load      (coef_load),
   .coef_load_addr (coef_load_addr),
   .coef_load_data (coef_load_data)
 );

 dma_reset_ctrl phase2_dma_reset_i (
   .clk         (pl_clk),
   .base_resetn (dma_base_resetn),
   .reset_btn_n (RESET_BTN_n),
   .sw_reset    (dma_sw_reset),
   .dma_resetn  (dma_resetn)
 );

 fxlms_replay_stream phase3_replay_i (
   .clk(pl_clk), .rst_n(dma_resetn), .enable(replay_enable),
   .s_tdata(dma_mm2s_tdata), .s_tkeep(dma_mm2s_tkeep), .s_tlast(dma_mm2s_tlast),
   .s_tvalid(dma_mm2s_tvalid), .s_tready(dma_mm2s_tready),
   .m_tdata(dma_s2mm_tdata), .m_tkeep(dma_s2mm_tkeep), .m_tlast(dma_s2mm_tlast),
   .m_tvalid(dma_s2mm_tvalid), .m_tready(dma_s2mm_tready),
   .busy(replay_busy), .sample_valid(replay_sample_valid),
   .coef_load(coef_load), .coef_load_addr(coef_load_addr),
   .coef_load_data(coef_load_data)
 );



 wire clk;
 assign clk = pl_clk;

 reg [24:0] clk_div;
  always_ff @(posedge clk) begin
    if (~RESET_BTN_n) clk_div <=25'h0;
    else clk_div <= clk_div + 1'b1;
  end


 assign LED = {dma_sw_reset, clk_div[24], RESET_BTN_n, pl_resetn} ;

endmodule
