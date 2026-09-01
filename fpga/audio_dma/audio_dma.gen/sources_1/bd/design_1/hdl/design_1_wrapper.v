//Copyright 1986-2022 Xilinx, Inc. All Rights Reserved.
//Copyright 2022-2024 Advanced Micro Devices, Inc. All Rights Reserved.
//--------------------------------------------------------------------------------
//Tool Version: Vivado v.2024.2 (lin64) Build 5239630 Fri Nov 08 22:34:34 MST 2024
//Date        : Tue Sep  1 14:53:15 2026
//Host        : prime running 64-bit Ubuntu 22.04.5 LTS
//Command     : generate_target design_1_wrapper.bd
//Design      : design_1_wrapper
//Purpose     : IP block netlist
//--------------------------------------------------------------------------------
`timescale 1 ps / 1 ps

module design_1_wrapper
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
  output [63:0]M_AXIS_MM2S_tdata;
  output [7:0]M_AXIS_MM2S_tkeep;
  output M_AXIS_MM2S_tlast;
  input M_AXIS_MM2S_tready;
  output M_AXIS_MM2S_tvalid;
  output [39:0]M_AXI_CTRL_araddr;
  output [2:0]M_AXI_CTRL_arprot;
  input M_AXI_CTRL_arready;
  output M_AXI_CTRL_arvalid;
  output [39:0]M_AXI_CTRL_awaddr;
  output [2:0]M_AXI_CTRL_awprot;
  input M_AXI_CTRL_awready;
  output M_AXI_CTRL_awvalid;
  output M_AXI_CTRL_bready;
  input [1:0]M_AXI_CTRL_bresp;
  input M_AXI_CTRL_bvalid;
  input [31:0]M_AXI_CTRL_rdata;
  output M_AXI_CTRL_rready;
  input [1:0]M_AXI_CTRL_rresp;
  input M_AXI_CTRL_rvalid;
  output [31:0]M_AXI_CTRL_wdata;
  input M_AXI_CTRL_wready;
  output [3:0]M_AXI_CTRL_wstrb;
  output M_AXI_CTRL_wvalid;
  input [63:0]S_AXIS_S2MM_tdata;
  input [7:0]S_AXIS_S2MM_tkeep;
  input S_AXIS_S2MM_tlast;
  output S_AXIS_S2MM_tready;
  input S_AXIS_S2MM_tvalid;
  output [0:0]dma_base_resetn;
  input dma_resetn;
  output pl_clk;
  output pl_resetn;

  wire [63:0]M_AXIS_MM2S_tdata;
  wire [7:0]M_AXIS_MM2S_tkeep;
  wire M_AXIS_MM2S_tlast;
  wire M_AXIS_MM2S_tready;
  wire M_AXIS_MM2S_tvalid;
  wire [39:0]M_AXI_CTRL_araddr;
  wire [2:0]M_AXI_CTRL_arprot;
  wire M_AXI_CTRL_arready;
  wire M_AXI_CTRL_arvalid;
  wire [39:0]M_AXI_CTRL_awaddr;
  wire [2:0]M_AXI_CTRL_awprot;
  wire M_AXI_CTRL_awready;
  wire M_AXI_CTRL_awvalid;
  wire M_AXI_CTRL_bready;
  wire [1:0]M_AXI_CTRL_bresp;
  wire M_AXI_CTRL_bvalid;
  wire [31:0]M_AXI_CTRL_rdata;
  wire M_AXI_CTRL_rready;
  wire [1:0]M_AXI_CTRL_rresp;
  wire M_AXI_CTRL_rvalid;
  wire [31:0]M_AXI_CTRL_wdata;
  wire M_AXI_CTRL_wready;
  wire [3:0]M_AXI_CTRL_wstrb;
  wire M_AXI_CTRL_wvalid;
  wire [63:0]S_AXIS_S2MM_tdata;
  wire [7:0]S_AXIS_S2MM_tkeep;
  wire S_AXIS_S2MM_tlast;
  wire S_AXIS_S2MM_tready;
  wire S_AXIS_S2MM_tvalid;
  wire [0:0]dma_base_resetn;
  wire dma_resetn;
  wire pl_clk;
  wire pl_resetn;

  design_1 design_1_i
       (.M_AXIS_MM2S_tdata(M_AXIS_MM2S_tdata),
        .M_AXIS_MM2S_tkeep(M_AXIS_MM2S_tkeep),
        .M_AXIS_MM2S_tlast(M_AXIS_MM2S_tlast),
        .M_AXIS_MM2S_tready(M_AXIS_MM2S_tready),
        .M_AXIS_MM2S_tvalid(M_AXIS_MM2S_tvalid),
        .M_AXI_CTRL_araddr(M_AXI_CTRL_araddr),
        .M_AXI_CTRL_arprot(M_AXI_CTRL_arprot),
        .M_AXI_CTRL_arready(M_AXI_CTRL_arready),
        .M_AXI_CTRL_arvalid(M_AXI_CTRL_arvalid),
        .M_AXI_CTRL_awaddr(M_AXI_CTRL_awaddr),
        .M_AXI_CTRL_awprot(M_AXI_CTRL_awprot),
        .M_AXI_CTRL_awready(M_AXI_CTRL_awready),
        .M_AXI_CTRL_awvalid(M_AXI_CTRL_awvalid),
        .M_AXI_CTRL_bready(M_AXI_CTRL_bready),
        .M_AXI_CTRL_bresp(M_AXI_CTRL_bresp),
        .M_AXI_CTRL_bvalid(M_AXI_CTRL_bvalid),
        .M_AXI_CTRL_rdata(M_AXI_CTRL_rdata),
        .M_AXI_CTRL_rready(M_AXI_CTRL_rready),
        .M_AXI_CTRL_rresp(M_AXI_CTRL_rresp),
        .M_AXI_CTRL_rvalid(M_AXI_CTRL_rvalid),
        .M_AXI_CTRL_wdata(M_AXI_CTRL_wdata),
        .M_AXI_CTRL_wready(M_AXI_CTRL_wready),
        .M_AXI_CTRL_wstrb(M_AXI_CTRL_wstrb),
        .M_AXI_CTRL_wvalid(M_AXI_CTRL_wvalid),
        .S_AXIS_S2MM_tdata(S_AXIS_S2MM_tdata),
        .S_AXIS_S2MM_tkeep(S_AXIS_S2MM_tkeep),
        .S_AXIS_S2MM_tlast(S_AXIS_S2MM_tlast),
        .S_AXIS_S2MM_tready(S_AXIS_S2MM_tready),
        .S_AXIS_S2MM_tvalid(S_AXIS_S2MM_tvalid),
        .dma_base_resetn(dma_base_resetn),
        .dma_resetn(dma_resetn),
        .pl_clk(pl_clk),
        .pl_resetn(pl_resetn));
endmodule
