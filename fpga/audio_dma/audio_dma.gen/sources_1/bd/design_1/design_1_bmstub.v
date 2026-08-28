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
  pl_resetn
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
  (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME CLK.PL_CLK, FREQ_HZ 100000000, FREQ_TOLERANCE_HZ 0, PHASE 0.0, CLK_DOMAIN design_1_zynq_ultra_ps_e_0_0_pl_clk0, ASSOCIATED_BUSIF M_AXIS_MM2S:S_AXIS_S2MM, INSERT_VIP 0" *)
  output pl_clk;
  (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 RST.PL_RESETN RST" *)
  (* X_INTERFACE_MODE = "master RST.PL_RESETN" *)
  (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME RST.PL_RESETN, POLARITY ACTIVE_LOW, INSERT_VIP 0" *)
  output pl_resetn;

  // stub module has no contents

endmodule
