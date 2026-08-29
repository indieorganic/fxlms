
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
 wire        dma_resetn;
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
   .S_AXIS_S2MM_tdata  (dma_s2mm_tdata),
   .S_AXIS_S2MM_tkeep  (dma_s2mm_tkeep),
   .S_AXIS_S2MM_tlast  (dma_s2mm_tlast),
   .S_AXIS_S2MM_tvalid (dma_s2mm_tvalid),
   .S_AXIS_S2MM_tready (dma_s2mm_tready),
   .dma_base_resetn    (dma_base_resetn),
   .dma_resetn         (dma_resetn),
   .dma_sw_reset       (dma_sw_reset),
   .pl_clk             (pl_clk),
   .pl_resetn          (pl_resetn)
 );

 dma_reset_ctrl phase2_dma_reset_i (
   .clk         (pl_clk),
   .base_resetn (dma_base_resetn),
   .reset_btn_n (RESET_BTN_n),
   .sw_reset    (dma_sw_reset),
   .dma_resetn  (dma_resetn)
 );

 audio_axis_loopback phase2_loopback_i (
   .aclk          (pl_clk),
   .aresetn       (dma_resetn),
   .s_axis_tdata  (dma_mm2s_tdata),
   .s_axis_tkeep  (dma_mm2s_tkeep),
   .s_axis_tlast  (dma_mm2s_tlast),
   .s_axis_tvalid (dma_mm2s_tvalid),
   .s_axis_tready (dma_mm2s_tready),
   .m_axis_tdata  (dma_s2mm_tdata),
   .m_axis_tkeep  (dma_s2mm_tkeep),
   .m_axis_tlast  (dma_s2mm_tlast),
   .m_axis_tvalid (dma_s2mm_tvalid),
   .m_axis_tready (dma_s2mm_tready)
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
