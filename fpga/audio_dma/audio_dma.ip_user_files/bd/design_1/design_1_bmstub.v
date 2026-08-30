// Copyright 1986-2022 Xilinx, Inc. All Rights Reserved.
// Copyright 2022-2026 Advanced Micro Devices, Inc. All Rights Reserved.
// -------------------------------------------------------------------------------

`timescale 1 ps / 1 ps

(* BLOCK_STUB = "true" *)
module design_1 (
  M_AXIS_MM2S_tdata,
  M_AXIS_MM2S_tkeep,
  M_AXIS_MM2S_tlast,
  M_AXIS_MM2S_tready,
  M_AXIS_MM2S_tvalid,
  S_AXIS_S2MM_tdata,
  S_AXIS_S2MM_tkeep,
  S_AXIS_S2MM_tlast,
  S_AXIS_S2MM_tready,
  S_AXIS_S2MM_tvalid,
  pl_clk,
  pl_resetn,
  dma_base_resetn,
  dma_resetn,
  M_AXI_CTRL_awaddr,
  M_AXI_CTRL_awprot,
  M_AXI_CTRL_awvalid,
  M_AXI_CTRL_awready,
  M_AXI_CTRL_wdata,
  M_AXI_CTRL_wstrb,
  M_AXI_CTRL_wvalid,
  M_AXI_CTRL_wready,
  M_AXI_CTRL_bresp,
  M_AXI_CTRL_bvalid,
  M_AXI_CTRL_bready,
  M_AXI_CTRL_araddr,
  M_AXI_CTRL_arprot,
  M_AXI_CTRL_arvalid,
  M_AXI_CTRL_arready,
  M_AXI_CTRL_rdata,
  M_AXI_CTRL_rresp,
  M_AXI_CTRL_rvalid,
  M_AXI_CTRL_rready
);

  (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_MM2S TDATA" *)
  (* X_INTERFACE_MODE = "master M_AXIS_MM2S" *)
  (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME M_AXIS_MM2S, TDATA_NUM_BYTES 8, TDEST_WIDTH 0, TID_WIDTH 0, TUSER_WIDTH 0, HAS_TREADY 1, HAS_TSTRB 0, HAS_TKEEP 1, HAS_TLAST 1, FREQ_HZ 100000000, PHASE 0.0, CLK_DOMAIN design_1_zynq_ultra_ps_e_0_0_pl_clk0, LAYERED_METADATA undef, INSERT_VIP 0" *)
  output [63:0]M_AXIS_MM2S_tdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_MM2S TKEEP" *)
  output [7:0]M_AXIS_MM2S_tkeep;
  (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_MM2S TLAST" *)
  output M_AXIS_MM2S_tlast;
  (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_MM2S TREADY" *)
  input M_AXIS_MM2S_tready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_MM2S TVALID" *)
  output M_AXIS_MM2S_tvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS_S2MM TDATA" *)
  (* X_INTERFACE_MODE = "slave S_AXIS_S2MM" *)
  (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME S_AXIS_S2MM, TDATA_NUM_BYTES 8, TDEST_WIDTH 0, TID_WIDTH 0, TUSER_WIDTH 0, HAS_TREADY 1, HAS_TSTRB 0, HAS_TKEEP 1, HAS_TLAST 1, FREQ_HZ 100000000, PHASE 0.0, CLK_DOMAIN design_1_zynq_ultra_ps_e_0_0_pl_clk0, LAYERED_METADATA undef, INSERT_VIP 0" *)
  input [63:0]S_AXIS_S2MM_tdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS_S2MM TKEEP" *)
  input [7:0]S_AXIS_S2MM_tkeep;
  (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS_S2MM TLAST" *)
  input S_AXIS_S2MM_tlast;
  (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS_S2MM TREADY" *)
  output S_AXIS_S2MM_tready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS_S2MM TVALID" *)
  input S_AXIS_S2MM_tvalid;
  (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 CLK.PL_CLK CLK" *)
  (* X_INTERFACE_MODE = "master CLK.PL_CLK" *)
  (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME CLK.PL_CLK, FREQ_HZ 100000000, FREQ_TOLERANCE_HZ 0, PHASE 0.0, CLK_DOMAIN design_1_zynq_ultra_ps_e_0_0_pl_clk0, ASSOCIATED_BUSIF M_AXIS_MM2S:S_AXIS_S2MM:M_AXI_CTRL, INSERT_VIP 0" *)
  output pl_clk;
  (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 RST.PL_RESETN RST" *)
  (* X_INTERFACE_MODE = "master RST.PL_RESETN" *)
  (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME RST.PL_RESETN, POLARITY ACTIVE_LOW, INSERT_VIP 0" *)
  output pl_resetn;
  (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 RST.DMA_BASE_RESETN RST" *)
  (* X_INTERFACE_MODE = "master RST.DMA_BASE_RESETN" *)
  (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME RST.DMA_BASE_RESETN, POLARITY ACTIVE_LOW, INSERT_VIP 0" *)
  output [0:0]dma_base_resetn;
  (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 RST.DMA_RESETN RST" *)
  (* X_INTERFACE_MODE = "slave RST.DMA_RESETN" *)
  (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME RST.DMA_RESETN, POLARITY ACTIVE_LOW, INSERT_VIP 0" *)
  input dma_resetn;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL AWADDR" *)
  (* X_INTERFACE_MODE = "master M_AXI_CTRL" *)
  (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME M_AXI_CTRL, DATA_WIDTH 32, PROTOCOL AXI4LITE, FREQ_HZ 100000000, ID_WIDTH 0, ADDR_WIDTH 40, AWUSER_WIDTH 0, ARUSER_WIDTH 0, WUSER_WIDTH 0, RUSER_WIDTH 0, BUSER_WIDTH 0, READ_WRITE_MODE READ_WRITE, HAS_BURST 0, HAS_LOCK 0, HAS_PROT 1, HAS_CACHE 0, HAS_QOS 0, HAS_REGION 0, HAS_WSTRB 1, HAS_BRESP 1, HAS_RRESP 1, SUPPORTS_NARROW_BURST 0, NUM_READ_OUTSTANDING 2, NUM_WRITE_OUTSTANDING 2, MAX_BURST_LENGTH 1, PHASE 0.0, CLK_DOMAIN design_1_zynq_ultra_ps_e_0_0_pl_clk0, NUM_READ_THREADS 1, NUM_WRITE_THREADS 1, RUSER_BITS_PER_BYTE 0, WUSER_BITS_PER_BYTE 0, INSERT_VIP 0" *)
  output [39:0]M_AXI_CTRL_awaddr;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL AWPROT" *)
  output [2:0]M_AXI_CTRL_awprot;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL AWVALID" *)
  output M_AXI_CTRL_awvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL AWREADY" *)
  input M_AXI_CTRL_awready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL WDATA" *)
  output [31:0]M_AXI_CTRL_wdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL WSTRB" *)
  output [3:0]M_AXI_CTRL_wstrb;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL WVALID" *)
  output M_AXI_CTRL_wvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL WREADY" *)
  input M_AXI_CTRL_wready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL BRESP" *)
  input [1:0]M_AXI_CTRL_bresp;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL BVALID" *)
  input M_AXI_CTRL_bvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL BREADY" *)
  output M_AXI_CTRL_bready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL ARADDR" *)
  output [39:0]M_AXI_CTRL_araddr;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL ARPROT" *)
  output [2:0]M_AXI_CTRL_arprot;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL ARVALID" *)
  output M_AXI_CTRL_arvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL ARREADY" *)
  input M_AXI_CTRL_arready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL RDATA" *)
  input [31:0]M_AXI_CTRL_rdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL RRESP" *)
  input [1:0]M_AXI_CTRL_rresp;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL RVALID" *)
  input M_AXI_CTRL_rvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL RREADY" *)
  output M_AXI_CTRL_rready;

  // stub module has no contents

endmodule
