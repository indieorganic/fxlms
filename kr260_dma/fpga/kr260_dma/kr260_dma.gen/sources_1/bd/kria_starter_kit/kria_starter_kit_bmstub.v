// Copyright 1986-2022 Xilinx, Inc. All Rights Reserved.
// Copyright 2022-2026 Advanced Micro Devices, Inc. All Rights Reserved.
// -------------------------------------------------------------------------------

`timescale 1 ps / 1 ps

(* BLOCK_STUB = "true" *)
module kria_starter_kit (
  M_AXIS_MM2S_tdata,
  M_AXIS_MM2S_tdest,
  M_AXIS_MM2S_tid,
  M_AXIS_MM2S_tkeep,
  M_AXIS_MM2S_tlast,
  M_AXIS_MM2S_tready,
  M_AXIS_MM2S_tuser,
  M_AXIS_MM2S_tvalid,
  fan_en_b,
  pl_resetn,
  pl_clk,
  peripheral_aresetn_100
);

  (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_MM2S TDATA" *)
  (* X_INTERFACE_MODE = "master M_AXIS_MM2S" *)
  (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME M_AXIS_MM2S, TDATA_NUM_BYTES 4, TDEST_WIDTH 4, TID_WIDTH 8, TUSER_WIDTH 16, HAS_TREADY 1, HAS_TSTRB 0, HAS_TKEEP 1, HAS_TLAST 1, FREQ_HZ 99999001, PHASE 0.0, CLK_DOMAIN kria_starter_kit_zynq_ultra_ps_e_0_0_pl_clk0, LAYERED_METADATA undef, INSERT_VIP 0" *)
  output [31:0]M_AXIS_MM2S_tdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_MM2S TDEST" *)
  output [3:0]M_AXIS_MM2S_tdest;
  (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_MM2S TID" *)
  output [7:0]M_AXIS_MM2S_tid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_MM2S TKEEP" *)
  output [3:0]M_AXIS_MM2S_tkeep;
  (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_MM2S TLAST" *)
  output M_AXIS_MM2S_tlast;
  (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_MM2S TREADY" *)
  input M_AXIS_MM2S_tready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_MM2S TUSER" *)
  output [15:0]M_AXIS_MM2S_tuser;
  (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_MM2S TVALID" *)
  output M_AXIS_MM2S_tvalid;
  (* X_INTERFACE_IGNORE = "true" *)
  output [0:0]fan_en_b;
  (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 RST.PL_RESETN RST" *)
  (* X_INTERFACE_MODE = "master RST.PL_RESETN" *)
  (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME RST.PL_RESETN, POLARITY ACTIVE_LOW, INSERT_VIP 0" *)
  output pl_resetn;
  (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 CLK.PL_CLK CLK" *)
  (* X_INTERFACE_MODE = "master CLK.PL_CLK" *)
  (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME CLK.PL_CLK, FREQ_HZ 99999001, FREQ_TOLERANCE_HZ 0, PHASE 0.0, CLK_DOMAIN kria_starter_kit_zynq_ultra_ps_e_0_0_pl_clk0, ASSOCIATED_BUSIF M_AXIS_MM2S, INSERT_VIP 0" *)
  output pl_clk;
  (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 RST.PERIPHERAL_ARESETN_100 RST" *)
  (* X_INTERFACE_MODE = "master RST.PERIPHERAL_ARESETN_100" *)
  (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME RST.PERIPHERAL_ARESETN_100, POLARITY ACTIVE_LOW, INSERT_VIP 0" *)
  output [0:0]peripheral_aresetn_100;

  // stub module has no contents

endmodule
