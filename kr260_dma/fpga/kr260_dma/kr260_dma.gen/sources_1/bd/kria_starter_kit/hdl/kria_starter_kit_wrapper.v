//Copyright 1986-2022 Xilinx, Inc. All Rights Reserved.
//Copyright 2022-2024 Advanced Micro Devices, Inc. All Rights Reserved.
//--------------------------------------------------------------------------------
//Tool Version: Vivado v.2024.2 (lin64) Build 5239630 Fri Nov 08 22:34:34 MST 2024
//Date        : Sun Sep 13 17:38:09 2026
//Host        : prime running 64-bit Ubuntu 22.04.5 LTS
//Command     : generate_target kria_starter_kit_wrapper.bd
//Design      : kria_starter_kit_wrapper
//Purpose     : IP block netlist
//--------------------------------------------------------------------------------
`timescale 1 ps / 1 ps

module kria_starter_kit_wrapper
   (M_AXIS_MM2S_tdata,
    M_AXIS_MM2S_tdest,
    M_AXIS_MM2S_tid,
    M_AXIS_MM2S_tkeep,
    M_AXIS_MM2S_tlast,
    M_AXIS_MM2S_tready,
    M_AXIS_MM2S_tuser,
    M_AXIS_MM2S_tvalid,
    fan_en_b,
    peripheral_aresetn_100,
    pl_clk,
    pl_resetn);
  output [31:0]M_AXIS_MM2S_tdata;
  output [3:0]M_AXIS_MM2S_tdest;
  output [7:0]M_AXIS_MM2S_tid;
  output [3:0]M_AXIS_MM2S_tkeep;
  output M_AXIS_MM2S_tlast;
  input M_AXIS_MM2S_tready;
  output [15:0]M_AXIS_MM2S_tuser;
  output M_AXIS_MM2S_tvalid;
  output [0:0]fan_en_b;
  output [0:0]peripheral_aresetn_100;
  output pl_clk;
  output pl_resetn;

  wire [31:0]M_AXIS_MM2S_tdata;
  wire [3:0]M_AXIS_MM2S_tdest;
  wire [7:0]M_AXIS_MM2S_tid;
  wire [3:0]M_AXIS_MM2S_tkeep;
  wire M_AXIS_MM2S_tlast;
  wire M_AXIS_MM2S_tready;
  wire [15:0]M_AXIS_MM2S_tuser;
  wire M_AXIS_MM2S_tvalid;
  wire [0:0]fan_en_b;
  wire [0:0]peripheral_aresetn_100;
  wire pl_clk;
  wire pl_resetn;

  kria_starter_kit kria_starter_kit_i
       (.M_AXIS_MM2S_tdata(M_AXIS_MM2S_tdata),
        .M_AXIS_MM2S_tdest(M_AXIS_MM2S_tdest),
        .M_AXIS_MM2S_tid(M_AXIS_MM2S_tid),
        .M_AXIS_MM2S_tkeep(M_AXIS_MM2S_tkeep),
        .M_AXIS_MM2S_tlast(M_AXIS_MM2S_tlast),
        .M_AXIS_MM2S_tready(M_AXIS_MM2S_tready),
        .M_AXIS_MM2S_tuser(M_AXIS_MM2S_tuser),
        .M_AXIS_MM2S_tvalid(M_AXIS_MM2S_tvalid),
        .fan_en_b(fan_en_b),
        .peripheral_aresetn_100(peripheral_aresetn_100),
        .pl_clk(pl_clk),
        .pl_resetn(pl_resetn));
endmodule
