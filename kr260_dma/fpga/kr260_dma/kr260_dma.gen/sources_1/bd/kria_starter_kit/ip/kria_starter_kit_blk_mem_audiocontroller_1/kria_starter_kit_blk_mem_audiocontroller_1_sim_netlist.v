// Copyright 1986-2022 Xilinx, Inc. All Rights Reserved.
// Copyright 2022-2024 Advanced Micro Devices, Inc. All Rights Reserved.
// --------------------------------------------------------------------------------
// Tool Version: Vivado v.2024.2 (lin64) Build 5239630 Fri Nov 08 22:34:34 MST 2024
// Date        : Sun Sep 13 15:55:15 2026
// Host        : prime running 64-bit Ubuntu 22.04.5 LTS
// Command     : write_verilog -force -mode funcsim
//               /data/fxlms/kr260_dma/fpga/kr260_dma/kr260_dma.gen/sources_1/bd/kria_starter_kit/ip/kria_starter_kit_blk_mem_audiocontroller_1/kria_starter_kit_blk_mem_audiocontroller_1_sim_netlist.v
// Design      : kria_starter_kit_blk_mem_audiocontroller_1
// Purpose     : This verilog netlist is a functional simulation representation of the design and should not be modified
//               or synthesized. This netlist cannot be used for SDF annotated simulation.
// Device      : xck26-sfvc784-2LV-c
// --------------------------------------------------------------------------------
`timescale 1 ps / 1 ps

(* CHECK_LICENSE_TYPE = "kria_starter_kit_blk_mem_audiocontroller_1,blk_mem_gen_v8_4_9,{}" *) (* downgradeipidentifiedwarnings = "yes" *) (* x_core_info = "blk_mem_gen_v8_4_9,Vivado 2024.2" *) 
(* NotValidForBitStream *)
module kria_starter_kit_blk_mem_audiocontroller_1
   (clka,
    rsta,
    ena,
    wea,
    addra,
    dina,
    douta,
    clkb,
    rstb,
    enb,
    web,
    addrb,
    dinb,
    doutb,
    rsta_busy,
    rstb_busy);
  (* x_interface_info = "xilinx.com:interface:bram:1.0 BRAM_PORTA CLK" *) (* x_interface_mode = "slave BRAM_PORTA" *) (* x_interface_parameter = "XIL_INTERFACENAME BRAM_PORTA, MEM_ADDRESS_MODE BYTE_ADDRESS, MEM_SIZE 8192, MEM_WIDTH 32, MEM_ECC NONE, MASTER_TYPE BRAM_CTRL, READ_WRITE_MODE READ_WRITE, READ_LATENCY 1" *) input clka;
  (* x_interface_info = "xilinx.com:interface:bram:1.0 BRAM_PORTA RST" *) input rsta;
  (* x_interface_info = "xilinx.com:interface:bram:1.0 BRAM_PORTA EN" *) input ena;
  (* x_interface_info = "xilinx.com:interface:bram:1.0 BRAM_PORTA WE" *) input [3:0]wea;
  (* x_interface_info = "xilinx.com:interface:bram:1.0 BRAM_PORTA ADDR" *) input [31:0]addra;
  (* x_interface_info = "xilinx.com:interface:bram:1.0 BRAM_PORTA DIN" *) input [31:0]dina;
  (* x_interface_info = "xilinx.com:interface:bram:1.0 BRAM_PORTA DOUT" *) output [31:0]douta;
  (* x_interface_info = "xilinx.com:interface:bram:1.0 BRAM_PORTB CLK" *) (* x_interface_mode = "slave BRAM_PORTB" *) (* x_interface_parameter = "XIL_INTERFACENAME BRAM_PORTB, MEM_ADDRESS_MODE BYTE_ADDRESS, MEM_SIZE 8192, MEM_WIDTH 32, MEM_ECC NONE, MASTER_TYPE BRAM_CTRL, READ_WRITE_MODE READ_WRITE, READ_LATENCY 1" *) input clkb;
  (* x_interface_info = "xilinx.com:interface:bram:1.0 BRAM_PORTB RST" *) input rstb;
  (* x_interface_info = "xilinx.com:interface:bram:1.0 BRAM_PORTB EN" *) input enb;
  (* x_interface_info = "xilinx.com:interface:bram:1.0 BRAM_PORTB WE" *) input [3:0]web;
  (* x_interface_info = "xilinx.com:interface:bram:1.0 BRAM_PORTB ADDR" *) input [31:0]addrb;
  (* x_interface_info = "xilinx.com:interface:bram:1.0 BRAM_PORTB DIN" *) input [31:0]dinb;
  (* x_interface_info = "xilinx.com:interface:bram:1.0 BRAM_PORTB DOUT" *) output [31:0]doutb;
  output rsta_busy;
  output rstb_busy;

  wire [31:0]addra;
  wire [31:0]addrb;
  wire clka;
  wire clkb;
  wire [31:0]dina;
  wire [31:0]dinb;
  wire [31:0]douta;
  wire [31:0]doutb;
  wire ena;
  wire enb;
  wire rsta;
  wire rsta_busy;
  wire rstb;
  wire rstb_busy;
  wire [3:0]wea;
  wire [3:0]web;
  wire NLW_U0_dbiterr_UNCONNECTED;
  wire NLW_U0_s_axi_arready_UNCONNECTED;
  wire NLW_U0_s_axi_awready_UNCONNECTED;
  wire NLW_U0_s_axi_bvalid_UNCONNECTED;
  wire NLW_U0_s_axi_dbiterr_UNCONNECTED;
  wire NLW_U0_s_axi_rlast_UNCONNECTED;
  wire NLW_U0_s_axi_rvalid_UNCONNECTED;
  wire NLW_U0_s_axi_sbiterr_UNCONNECTED;
  wire NLW_U0_s_axi_wready_UNCONNECTED;
  wire NLW_U0_sbiterr_UNCONNECTED;
  wire [31:0]NLW_U0_rdaddrecc_UNCONNECTED;
  wire [3:0]NLW_U0_s_axi_bid_UNCONNECTED;
  wire [1:0]NLW_U0_s_axi_bresp_UNCONNECTED;
  wire [31:0]NLW_U0_s_axi_rdaddrecc_UNCONNECTED;
  wire [31:0]NLW_U0_s_axi_rdata_UNCONNECTED;
  wire [3:0]NLW_U0_s_axi_rid_UNCONNECTED;
  wire [1:0]NLW_U0_s_axi_rresp_UNCONNECTED;

  (* C_ADDRA_WIDTH = "32" *) 
  (* C_ADDRB_WIDTH = "32" *) 
  (* C_ALGORITHM = "1" *) 
  (* C_AXI_ID_WIDTH = "4" *) 
  (* C_AXI_SLAVE_TYPE = "0" *) 
  (* C_AXI_TYPE = "1" *) 
  (* C_BYTE_SIZE = "8" *) 
  (* C_COMMON_CLK = "0" *) 
  (* C_COUNT_18K_BRAM = "0" *) 
  (* C_COUNT_36K_BRAM = "2" *) 
  (* C_CTRL_ECC_ALGO = "NONE" *) 
  (* C_DEFAULT_DATA = "0" *) 
  (* C_DISABLE_WARN_BHV_COLL = "0" *) 
  (* C_DISABLE_WARN_BHV_RANGE = "0" *) 
  (* C_ELABORATION_DIR = "./" *) 
  (* C_ENABLE_32BIT_ADDRESS = "1" *) 
  (* C_EN_DEEPSLEEP_PIN = "0" *) 
  (* C_EN_ECC_PIPE = "0" *) 
  (* C_EN_RDADDRA_CHG = "0" *) 
  (* C_EN_RDADDRB_CHG = "0" *) 
  (* C_EN_SAFETY_CKT = "1" *) 
  (* C_EN_SHUTDOWN_PIN = "0" *) 
  (* C_EN_SLEEP_PIN = "0" *) 
  (* C_EST_POWER_SUMMARY = "Estimated Power for IP     :     5.860378 mW" *) 
  (* C_FAMILY = "zynquplus" *) 
  (* C_HAS_AXI_ID = "0" *) 
  (* C_HAS_ENA = "1" *) 
  (* C_HAS_ENB = "1" *) 
  (* C_HAS_INJECTERR = "0" *) 
  (* C_HAS_MEM_OUTPUT_REGS_A = "0" *) 
  (* C_HAS_MEM_OUTPUT_REGS_B = "0" *) 
  (* C_HAS_MUX_OUTPUT_REGS_A = "0" *) 
  (* C_HAS_MUX_OUTPUT_REGS_B = "0" *) 
  (* C_HAS_REGCEA = "0" *) 
  (* C_HAS_REGCEB = "0" *) 
  (* C_HAS_RSTA = "1" *) 
  (* C_HAS_RSTB = "1" *) 
  (* C_HAS_SOFTECC_INPUT_REGS_A = "0" *) 
  (* C_HAS_SOFTECC_OUTPUT_REGS_B = "0" *) 
  (* C_INITA_VAL = "0" *) 
  (* C_INITB_VAL = "0" *) 
  (* C_INIT_FILE = "NONE" *) 
  (* C_INIT_FILE_NAME = "no_coe_file_loaded" *) 
  (* C_INTERFACE_TYPE = "0" *) 
  (* C_LOAD_INIT_FILE = "0" *) 
  (* C_MEM_TYPE = "2" *) 
  (* C_MUX_PIPELINE_STAGES = "0" *) 
  (* C_PRIM_TYPE = "1" *) 
  (* C_READ_DEPTH_A = "2048" *) 
  (* C_READ_DEPTH_B = "2048" *) 
  (* C_READ_LATENCY_A = "1" *) 
  (* C_READ_LATENCY_B = "1" *) 
  (* C_READ_WIDTH_A = "32" *) 
  (* C_READ_WIDTH_B = "32" *) 
  (* C_RSTRAM_A = "0" *) 
  (* C_RSTRAM_B = "0" *) 
  (* C_RST_PRIORITY_A = "CE" *) 
  (* C_RST_PRIORITY_B = "CE" *) 
  (* C_SIM_COLLISION_CHECK = "ALL" *) 
  (* C_USE_BRAM_BLOCK = "1" *) 
  (* C_USE_BYTE_WEA = "1" *) 
  (* C_USE_BYTE_WEB = "1" *) 
  (* C_USE_DEFAULT_DATA = "0" *) 
  (* C_USE_ECC = "0" *) 
  (* C_USE_SOFTECC = "0" *) 
  (* C_USE_URAM = "0" *) 
  (* C_WEA_WIDTH = "4" *) 
  (* C_WEB_WIDTH = "4" *) 
  (* C_WRITE_DEPTH_A = "2048" *) 
  (* C_WRITE_DEPTH_B = "2048" *) 
  (* C_WRITE_MODE_A = "WRITE_FIRST" *) 
  (* C_WRITE_MODE_B = "WRITE_FIRST" *) 
  (* C_WRITE_WIDTH_A = "32" *) 
  (* C_WRITE_WIDTH_B = "32" *) 
  (* C_XDEVICEFAMILY = "zynquplus" *) 
  (* downgradeipidentifiedwarnings = "yes" *) 
  (* is_du_within_envelope = "true" *) 
  kria_starter_kit_blk_mem_audiocontroller_1_blk_mem_gen_v8_4_9 U0
       (.addra({1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,addra[12:2],1'b0,1'b0}),
        .addrb({1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,addrb[12:2],1'b0,1'b0}),
        .clka(clka),
        .clkb(clkb),
        .dbiterr(NLW_U0_dbiterr_UNCONNECTED),
        .deepsleep(1'b0),
        .dina(dina),
        .dinb(dinb),
        .douta(douta),
        .doutb(doutb),
        .eccpipece(1'b0),
        .ena(ena),
        .enb(enb),
        .injectdbiterr(1'b0),
        .injectsbiterr(1'b0),
        .rdaddrecc(NLW_U0_rdaddrecc_UNCONNECTED[31:0]),
        .regcea(1'b1),
        .regceb(1'b1),
        .rsta(rsta),
        .rsta_busy(rsta_busy),
        .rstb(rstb),
        .rstb_busy(rstb_busy),
        .s_aclk(1'b0),
        .s_aresetn(1'b0),
        .s_axi_araddr({1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0}),
        .s_axi_arburst({1'b0,1'b0}),
        .s_axi_arid({1'b0,1'b0,1'b0,1'b0}),
        .s_axi_arlen({1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0}),
        .s_axi_arready(NLW_U0_s_axi_arready_UNCONNECTED),
        .s_axi_arsize({1'b0,1'b0,1'b0}),
        .s_axi_arvalid(1'b0),
        .s_axi_awaddr({1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0}),
        .s_axi_awburst({1'b0,1'b0}),
        .s_axi_awid({1'b0,1'b0,1'b0,1'b0}),
        .s_axi_awlen({1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0}),
        .s_axi_awready(NLW_U0_s_axi_awready_UNCONNECTED),
        .s_axi_awsize({1'b0,1'b0,1'b0}),
        .s_axi_awvalid(1'b0),
        .s_axi_bid(NLW_U0_s_axi_bid_UNCONNECTED[3:0]),
        .s_axi_bready(1'b0),
        .s_axi_bresp(NLW_U0_s_axi_bresp_UNCONNECTED[1:0]),
        .s_axi_bvalid(NLW_U0_s_axi_bvalid_UNCONNECTED),
        .s_axi_dbiterr(NLW_U0_s_axi_dbiterr_UNCONNECTED),
        .s_axi_injectdbiterr(1'b0),
        .s_axi_injectsbiterr(1'b0),
        .s_axi_rdaddrecc(NLW_U0_s_axi_rdaddrecc_UNCONNECTED[31:0]),
        .s_axi_rdata(NLW_U0_s_axi_rdata_UNCONNECTED[31:0]),
        .s_axi_rid(NLW_U0_s_axi_rid_UNCONNECTED[3:0]),
        .s_axi_rlast(NLW_U0_s_axi_rlast_UNCONNECTED),
        .s_axi_rready(1'b0),
        .s_axi_rresp(NLW_U0_s_axi_rresp_UNCONNECTED[1:0]),
        .s_axi_rvalid(NLW_U0_s_axi_rvalid_UNCONNECTED),
        .s_axi_sbiterr(NLW_U0_s_axi_sbiterr_UNCONNECTED),
        .s_axi_wdata({1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0}),
        .s_axi_wlast(1'b0),
        .s_axi_wready(NLW_U0_s_axi_wready_UNCONNECTED),
        .s_axi_wstrb({1'b0,1'b0,1'b0,1'b0}),
        .s_axi_wvalid(1'b0),
        .sbiterr(NLW_U0_sbiterr_UNCONNECTED),
        .shutdown(1'b0),
        .sleep(1'b0),
        .wea(wea),
        .web(web));
endmodule
`pragma protect begin_protected
`pragma protect version = 1
`pragma protect encrypt_agent = "XILINX"
`pragma protect encrypt_agent_info = "Xilinx Encryption Tool 2024.2"
`pragma protect key_keyowner="Synopsys", key_keyname="SNPS-VCS-RSA-2", key_method="rsa"
`pragma protect encoding = (enctype="BASE64", line_length=76, bytes=128)
`pragma protect key_block
FPXllyX2NFs/RMngGqZy2bLYbZr92CdofeZrJOHklWXExpaPgHNYp2Lzm4MnflbnrfSkCmLwwKT5
zfRgEip7FKQ5Zhb73p0MAIADixBZ/ZRt4hQkJL0T9brm0waLHfanjnov2aCX6jN3LbQc3ujmDga6
Dd73k78u4xjRTDv1/P4=

`pragma protect key_keyowner="Aldec", key_keyname="ALDEC15_001", key_method="rsa"
`pragma protect encoding = (enctype="BASE64", line_length=76, bytes=256)
`pragma protect key_block
kr7VKKvChFoiyRCReag+OvU3jnmG9pN0cv+BxhNmMKLthg/ksgNZyU3L+fQ7cmIQELtlUjwjkBAP
Jjq5RsCnHbJxj+Ys1GNhriiBsxLqxWCP8onhAVvgZN2xZFOih0UWpqlU8NVP8Eww1ohvkDgxTstC
3kDmYehxIUJjqCC/mgRZmuezqugrFdubYmBoz16tUvD17iA5qqCIMS9xSIXYp2LBNekmWEwrVqzu
R4koEo4UlXl/CEw0XY3QvMoHnlXgu6N/6sc+nxZtKSwjiMVvGnZE9UVvJPAC3Hn3zKFGlK53mmGO
Tj0dWzhwX0ahSYzkyJC/HLdbGZmriL2UNvDyFw==

`pragma protect key_keyowner="Mentor Graphics Corporation", key_keyname="MGC-VELOCE-RSA", key_method="rsa"
`pragma protect encoding = (enctype="BASE64", line_length=76, bytes=128)
`pragma protect key_block
CaLc9FGt3AdRHfNtGAsGFY/QEvHY1Vv4TvvgCDsdDMqiuDeLizFJDJeskBWjeKDoE2cufK8TxiBq
mySRQNJoeOKnxTiDdf+Rx6m0iR6h/YeswegYwgghpM5KVrl6mSwF3+4yEovPM7a+9ArDQ5vl+WT8
SilNGzyW0KnTwe7+szs=

`pragma protect key_keyowner="Mentor Graphics Corporation", key_keyname="MGC-VERIF-SIM-RSA-2", key_method="rsa"
`pragma protect encoding = (enctype="BASE64", line_length=76, bytes=256)
`pragma protect key_block
cEnudSW1X71p0Xuq6jrXOxHnBku87IA0RA3zKqmeZHZM0r+9rEm5MSzX8RecnQ994yiqeyxbIH2l
fGEzUzr0ZzryS3fkf2LnJuB39f2YARW9eVCSiaeWaraZuY1l89T+h3vgdlurS/1LIraYLS1MyOXa
6F1LAcQp3W4OO4ctc3q1FRMZGldRS1biMsKwJ8Lxj8NEOm67UfgFrJNQAxbVXEfbWRWhKtwNxcTB
JbgC8j4EHkIA46mzoHloeBAL6KieplQUBjKXSSTb66rxglbFhWLy+mirROHcocu9J4ZbvTRYZEww
4lso1lqAllVLAoKYqa3WImZuSRoTbGDngBt9Lg==

`pragma protect key_keyowner="Real Intent", key_keyname="RI-RSA-KEY-1", key_method="rsa"
`pragma protect encoding = (enctype="BASE64", line_length=76, bytes=256)
`pragma protect key_block
rOyI+x4PlmKcVSFoN3oKgSYpVlmYxc194Ej04il/YmBg10xopy4zmtu5sdCP/uGSNYcNGWeAiw01
mNf98KyNgTUFXruHCA38qjhhEIvl4vfWWn3W3mFRxrIuwmnreT6qTvgMaxIkCdVBDP7Iy7O6WmCf
3Va5X5hnCHhtXgX5UYniBHiLjmupv63B8XMAYDH2n6mQ3H0DF7mtb7psBafd0Z6+IWUbmzwMtKrf
ZrRJBGAhNT0i1KrEjEh/rWjN7Z7N32zQ+Pl1kc5gYCQIX5McfdTdqSaRVXZ/HF90ymS7/8d5LDyj
Er+ORdcjnOn6oAyY4PuUUl4OYUHv5k+RglTe5Q==

`pragma protect key_keyowner="Xilinx", key_keyname="xilinxt_2023_11", key_method="rsa"
`pragma protect encoding = (enctype="BASE64", line_length=76, bytes=256)
`pragma protect key_block
bJa7kPSpDipzoJoQu1APEjc8vFLqBfQZK/grZvWijD7/FgMTerFCWLUY6n8DWeGdvjXvTeyrqCHE
2rP/H57wUqPC8tIJlGm6ZYQGjZ3TgYqLrJshDE5zYMTO//q0vuSraWvZP7A7SLuW6y7tFE/nplpx
L8gbYORx6j70okGUwnamCMS9yhFr7Z2QTJne1k4GNFGvy66URk3k5cBPl5j4/1yc4xGV+aWYl6L8
q8RorRU/CltObHKrji/jdiY1WtdGrkpRyCEFc+XNPazL9xSLLu5bz6XlvKwoks+8a5KYT/VFUovM
JbM0bpAXM8Z7rGaPuXjqXtZBg5praTZLu/WNcA==

`pragma protect key_keyowner="Metrics Technologies Inc.", key_keyname="DSim", key_method="rsa"
`pragma protect encoding = (enctype="BASE64", line_length=76, bytes=256)
`pragma protect key_block
PYKBDinOGc/kIVdFzXrz2wA4/QNFxLDrQfTWfR5TjYE6bm49vrZi0bawcr9HXp4OP1+XxPLB3oCP
oV5e/rYeDln531ebt8yEg27XCoSHEX4FU8oG8aBJ8fqgWayOnAMJt025WodOxuZXbhT1zPo7J3uh
6iO9Mv7RtYE2fZ1W+G8oN//FTOEJYPWlKYnt0cDeZrN3I4rHHptZHuu7l8T+df0PYea3x6U3Mvkl
ojZ+TwQtdu0NuYY5j3QNgx3+W2XYq1M773FAnEz/deW54EjE+jf1jjrBk2pl8SYxeKuutS15oPVF
eHdqXYVcJxoUY5JH8z04lITKEnZ4oq6sYS6dog==

`pragma protect key_keyowner="Atrenta", key_keyname="ATR-SG-RSA-1", key_method="rsa"
`pragma protect encoding = (enctype="BASE64", line_length=76, bytes=384)
`pragma protect key_block
tl+2vFCWZ583gQGsVC7oopz2NCKBiJ9uOHYBGzJZheOHJMqI/ehNvo25l710eBx00tztXzM30AH6
ZhAJg+kJwE2jO0MV5fmG5dnwXmLqoGEJMBs7xwWxvYK7w/0z9M0AJKD7HnuC+IiLhNU/fIxyuE+I
+vWqp//RcfY0tMMp2I2J1yEW6GUahS1ve/4JchssZ7Xu7VthoSDWXMQWATbvsUsDzeSo2+Ruz8Kq
Dc05HqEU8NgBxDPPEKLCcdKLp4byglwj7iCAtCjsPy8P18qjgb2sycFjNgmaiNMMB51WqeD+hneG
hLOue9bqVdEojkrb3q4WbsGZKz0bAGsryxslOlYHP1b8vey3yI2ixA80wyERe8d3GRIeZiSxGykH
qWxsE6x/iyi8QRb5mXZPMApA+Fln8tYmn7+1rFCm8gF4gJWhr1PsSJqTi658symGrzT0Ghjvf2QL
SvvoaeNdy0pOsWs7jLBFndd4GiFA+9K6Y33sziLToU9EvvFokENIslod

`pragma protect key_keyowner="Cadence Design Systems.", key_keyname="CDS_RSA_KEY_VER_1", key_method="rsa"
`pragma protect encoding = (enctype="BASE64", line_length=76, bytes=256)
`pragma protect key_block
oYiCujFRj1F3wKsGZlHR9niEtR9MLXEVAVfy+f/3xrmpW6Ye5a+fBCvm4TH+iRQefGHNdMPnzTNW
K/pEPAS9uMJjOdFiu+APT+LYrSRnEg4W0dX5buSDGM6LBWAuMseoTMjbJJoYDGLRckJgW43E30mX
ej4823nkbfwc+Ecbrup825qLyv8RTQLNHafvJA5lSapdqXwnlOIYRmcHn+sfAh5pGv9kW9aokcdh
ObR2XYxX99rYloyvz3x0pmjxD5ILW4SQMB1IUEuuyqX6eb5IQ+kZ41hjvsHIuQH29vzpCfV9Jqha
WC5yxxK1R+cleZSKD1H1gVzbTei8uFs/91Bgeg==

`pragma protect key_keyowner="Synplicity", key_keyname="SYNP15_1", key_method="rsa"
`pragma protect encoding = (enctype="BASE64", line_length=76, bytes=256)
`pragma protect key_block
urNc+S8AFPj+GVFdqJE5V7P8O6QI6MA3nkwYb8NKbYbVufnXKg6voJIRYYeYr7EOa8mrqirozWbY
Lln9SLWnkaAy2LvL/N6WahoQdCt++4RH+xe768XvSrVUFPrIwZRixqMLurc/tPov4i5P/ukZKl18
ZPZvXRzUNlvCZnMPcF+5QCQihqPbjcZ0YyGgWgX/ipTGG3sNqmylGN7qLa4Rgqu/mB5a2xVyu5Wc
911+/X3VVFx697WVaP5V0SbOzYN8R8+8B8kdznwixMA+f4lSbBXyRysVOSzYjo8bKEMqyKMVBQn9
xDmEuV0DvVWXdO7VPvWA1LuJFwS07OxeI2GCcQ==

`pragma protect key_keyowner="Mentor Graphics Corporation", key_keyname="MGC-PREC-RSA", key_method="rsa"
`pragma protect encoding = (enctype="BASE64", line_length=76, bytes=256)
`pragma protect key_block
QcP7fsLZxaDrG29e9HQeXfu2TsKsdyW7Yc1vWct6lbmDEfXkWMU1fFWSPIjPzRc9UOnfEu0bRn+B
D+8MWokqes3WF7txljBmgUPiNGZ8arUU6ENa/IY/Wv7iaB/ZKM5PtdnFAkjDIrYyKFCTz/U6Yzwi
hBGGarK/wYQOLzeeKRewiPTiNUL7tztWuMZ1t1msxD951EeKrwjrjcXIIuf/TzrOGUOlWgjHlnrl
4Q/lfMAnRLBNTSWG+5wWewCE8jK2X/gJ5AV4p3x1WP3+JglbxpP39l3pzedXqciZPbuz2XlFnRPV
KByaUaAShzJ56p8+0HjWebibqQdieGNPiPWW0Q==

`pragma protect data_method = "AES128-CBC"
`pragma protect encoding = (enctype = "BASE64", line_length = 76, bytes = 64752)
`pragma protect data_block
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
`pragma protect end_protected
`ifndef GLBL
`define GLBL
`timescale  1 ps / 1 ps

module glbl ();

    parameter ROC_WIDTH = 100000;
    parameter TOC_WIDTH = 0;
    parameter GRES_WIDTH = 10000;
    parameter GRES_START = 10000;

//--------   STARTUP Globals --------------
    wire GSR;
    wire GTS;
    wire GWE;
    wire PRLD;
    wire GRESTORE;
    tri1 p_up_tmp;
    tri (weak1, strong0) PLL_LOCKG = p_up_tmp;

    wire PROGB_GLBL;
    wire CCLKO_GLBL;
    wire FCSBO_GLBL;
    wire [3:0] DO_GLBL;
    wire [3:0] DI_GLBL;
   
    reg GSR_int;
    reg GTS_int;
    reg PRLD_int;
    reg GRESTORE_int;

//--------   JTAG Globals --------------
    wire JTAG_TDO_GLBL;
    wire JTAG_TCK_GLBL;
    wire JTAG_TDI_GLBL;
    wire JTAG_TMS_GLBL;
    wire JTAG_TRST_GLBL;

    reg JTAG_CAPTURE_GLBL;
    reg JTAG_RESET_GLBL;
    reg JTAG_SHIFT_GLBL;
    reg JTAG_UPDATE_GLBL;
    reg JTAG_RUNTEST_GLBL;

    reg JTAG_SEL1_GLBL = 0;
    reg JTAG_SEL2_GLBL = 0 ;
    reg JTAG_SEL3_GLBL = 0;
    reg JTAG_SEL4_GLBL = 0;

    reg JTAG_USER_TDO1_GLBL = 1'bz;
    reg JTAG_USER_TDO2_GLBL = 1'bz;
    reg JTAG_USER_TDO3_GLBL = 1'bz;
    reg JTAG_USER_TDO4_GLBL = 1'bz;

    assign (strong1, weak0) GSR = GSR_int;
    assign (strong1, weak0) GTS = GTS_int;
    assign (weak1, weak0) PRLD = PRLD_int;
    assign (strong1, weak0) GRESTORE = GRESTORE_int;

    initial begin
	GSR_int = 1'b1;
	PRLD_int = 1'b1;
	#(ROC_WIDTH)
	GSR_int = 1'b0;
	PRLD_int = 1'b0;
    end

    initial begin
	GTS_int = 1'b1;
	#(TOC_WIDTH)
	GTS_int = 1'b0;
    end

    initial begin 
	GRESTORE_int = 1'b0;
	#(GRES_START);
	GRESTORE_int = 1'b1;
	#(GRES_WIDTH);
	GRESTORE_int = 1'b0;
    end

endmodule
`endif
