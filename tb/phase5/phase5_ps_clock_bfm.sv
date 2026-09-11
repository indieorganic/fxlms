`timescale 1ns/1ps
// Simulation-only PS AXI-Lite master and ideal audio clock. No DDR/DMA model.
module design_1
   (M_AXIS_MM2S_tdata,
    M_AXIS_MM2S_tkeep,
    M_AXIS_MM2S_tlast,
    M_AXIS_MM2S_tready,
    M_AXIS_MM2S_tvalid,
    M_AXI_CTRL_araddr,
    M_AXI_CTRL_arprot,
    M_AXI_CTRL_arready,
    M_AXI_CTRL_arvalid,
    M_AXI_CTRL_awaddr,
    M_AXI_CTRL_awprot,
    M_AXI_CTRL_awready,
    M_AXI_CTRL_awvalid,
    M_AXI_CTRL_bready,
    M_AXI_CTRL_bresp,
    M_AXI_CTRL_bvalid,
    M_AXI_CTRL_rdata,
    M_AXI_CTRL_rready,
    M_AXI_CTRL_rresp,
    M_AXI_CTRL_rvalid,
    M_AXI_CTRL_wdata,
    M_AXI_CTRL_wready,
    M_AXI_CTRL_wstrb,
    M_AXI_CTRL_wvalid,
    S_AXIS_S2MM_tdata,
    S_AXIS_S2MM_tkeep,
    S_AXIS_S2MM_tlast,
    S_AXIS_S2MM_tready,
    S_AXIS_S2MM_tvalid,
    dma_base_resetn,
    dma_resetn,
    pl_clk,
    pl_resetn);
  output reg [63:0]M_AXIS_MM2S_tdata;
  output reg [7:0]M_AXIS_MM2S_tkeep;
  output reg M_AXIS_MM2S_tlast;
  input M_AXIS_MM2S_tready;
  output reg M_AXIS_MM2S_tvalid;
  output reg [39:0]M_AXI_CTRL_araddr;
  output reg [2:0]M_AXI_CTRL_arprot;
  input M_AXI_CTRL_arready;
  output reg M_AXI_CTRL_arvalid;
  output reg [39:0]M_AXI_CTRL_awaddr;
  output reg [2:0]M_AXI_CTRL_awprot;
  input M_AXI_CTRL_awready;
  output reg M_AXI_CTRL_awvalid;
  output reg M_AXI_CTRL_bready;
  input [1:0]M_AXI_CTRL_bresp;
  input M_AXI_CTRL_bvalid;
  input [31:0]M_AXI_CTRL_rdata;
  output reg M_AXI_CTRL_rready;
  input [1:0]M_AXI_CTRL_rresp;
  input M_AXI_CTRL_rvalid;
  output reg [31:0]M_AXI_CTRL_wdata;
  input M_AXI_CTRL_wready;
  output reg [3:0]M_AXI_CTRL_wstrb;
  output reg M_AXI_CTRL_wvalid;
  input [63:0]S_AXIS_S2MM_tdata;
  input [7:0]S_AXIS_S2MM_tkeep;
  input S_AXIS_S2MM_tlast;
  output reg S_AXIS_S2MM_tready;
  input S_AXIS_S2MM_tvalid;
  output reg [0:0]dma_base_resetn;
  input dma_resetn;
  output reg pl_clk;
  output reg pl_resetn;


  initial begin
    M_AXIS_MM2S_tdata=0;
    M_AXIS_MM2S_tkeep=0;
    M_AXIS_MM2S_tlast=0;
    M_AXIS_MM2S_tvalid=0;
    M_AXI_CTRL_araddr=0;
    M_AXI_CTRL_arprot=0;
    M_AXI_CTRL_arvalid=0;
    M_AXI_CTRL_awaddr=0;
    M_AXI_CTRL_awprot=0;
    M_AXI_CTRL_awvalid=0;
    M_AXI_CTRL_bready=0;
    M_AXI_CTRL_rready=0;
    M_AXI_CTRL_wdata=0;
    M_AXI_CTRL_wstrb=0;
    M_AXI_CTRL_wvalid=0;
    S_AXIS_S2MM_tready=0;
    dma_base_resetn=0;
    pl_clk=0;
    pl_resetn=0;
    M_AXI_CTRL_bready=1; M_AXI_CTRL_rready=1; S_AXIS_S2MM_tready=1;
    #100; pl_resetn=1;dma_base_resetn=1;
  end
  always #6.25 pl_clk=~pl_clk;
  task automatic write_reg(input int addr,value);
    @(negedge pl_clk);M_AXI_CTRL_awaddr=addr;M_AXI_CTRL_awvalid=1;
    do @(posedge pl_clk);while(!M_AXI_CTRL_awready);
    @(negedge pl_clk);M_AXI_CTRL_awvalid=0;
    repeat(2) @(negedge pl_clk);
    M_AXI_CTRL_wdata=value;M_AXI_CTRL_wstrb=15;M_AXI_CTRL_wvalid=1;
    do @(posedge pl_clk);while(!M_AXI_CTRL_wready);
    @(negedge pl_clk);M_AXI_CTRL_wvalid=0;
    wait(M_AXI_CTRL_bvalid);@(negedge pl_clk);
  endtask
  task automatic read_reg(input int addr,output int value);
    @(negedge pl_clk);M_AXI_CTRL_araddr=addr;M_AXI_CTRL_arvalid=1;
    do @(posedge pl_clk);while(!M_AXI_CTRL_arready);
    @(negedge pl_clk);M_AXI_CTRL_arvalid=0;
    wait(M_AXI_CTRL_rvalid);value=M_AXI_CTRL_rdata;
    @(negedge pl_clk);
  endtask
endmodule

// Behavioral stand-in for Clocking Wizard; does not validate the MMCM.
module clk_wiz_0(input clk_in1,resetn,output logic clk_out1=0,output wire locked);
  assign locked=resetn;
  always #20.345052083 clk_out1=~clk_out1;
endmodule
