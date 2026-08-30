//Copyright 1986-2022 Xilinx, Inc. All Rights Reserved.
//Copyright 2022-2024 Advanced Micro Devices, Inc. All Rights Reserved.
//--------------------------------------------------------------------------------
//Tool Version: Vivado v.2024.2 (lin64) Build 5239630 Fri Nov 08 22:34:34 MST 2024
//Date        : Sat Aug 29 12:29:33 2026
//Host        : prime running 64-bit Ubuntu 22.04.5 LTS
//Command     : generate_target design_1.bd
//Design      : design_1
//Purpose     : IP block netlist
//--------------------------------------------------------------------------------
`timescale 1 ps / 1 ps

(* CORE_GENERATION_INFO = "design_1,IP_Integrator,{x_ipVendor=xilinx.com,x_ipLibrary=BlockDiagram,x_ipName=design_1,x_ipVersion=1.00.a,x_ipLanguage=VERILOG,numBlks=6,numReposBlks=6,numNonXlnxBlks=0,numHierBlks=0,maxHierDepth=0,numSysgenBlks=0,numHlsBlks=0,numHdlrefBlks=0,numPkgbdBlks=0,bdsource=USER,synth_mode=Hierarchical}" *) (* HW_HANDOFF = "design_1.hwdef" *) 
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
  (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_MM2S TDATA" *) (* X_INTERFACE_MODE = "Master" *) (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME M_AXIS_MM2S, CLK_DOMAIN design_1_zynq_ultra_ps_e_0_0_pl_clk0, FREQ_HZ 100000000, HAS_TKEEP 1, HAS_TLAST 1, HAS_TREADY 1, HAS_TSTRB 0, INSERT_VIP 0, LAYERED_METADATA undef, PHASE 0.0, TDATA_NUM_BYTES 8, TDEST_WIDTH 0, TID_WIDTH 0, TUSER_WIDTH 0" *) output [63:0]M_AXIS_MM2S_tdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_MM2S TKEEP" *) output [7:0]M_AXIS_MM2S_tkeep;
  (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_MM2S TLAST" *) output M_AXIS_MM2S_tlast;
  (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_MM2S TREADY" *) input M_AXIS_MM2S_tready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_MM2S TVALID" *) output M_AXIS_MM2S_tvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL ARADDR" *) (* X_INTERFACE_MODE = "Master" *) (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME M_AXI_CTRL, ADDR_WIDTH 40, ARUSER_WIDTH 0, AWUSER_WIDTH 0, BUSER_WIDTH 0, CLK_DOMAIN design_1_zynq_ultra_ps_e_0_0_pl_clk0, DATA_WIDTH 32, FREQ_HZ 100000000, HAS_BRESP 1, HAS_BURST 0, HAS_CACHE 0, HAS_LOCK 0, HAS_PROT 1, HAS_QOS 0, HAS_REGION 0, HAS_RRESP 1, HAS_WSTRB 1, ID_WIDTH 0, INSERT_VIP 0, MAX_BURST_LENGTH 1, NUM_READ_OUTSTANDING 2, NUM_READ_THREADS 1, NUM_WRITE_OUTSTANDING 2, NUM_WRITE_THREADS 1, PHASE 0.0, PROTOCOL AXI4LITE, READ_WRITE_MODE READ_WRITE, RUSER_BITS_PER_BYTE 0, RUSER_WIDTH 0, SUPPORTS_NARROW_BURST 0, WUSER_BITS_PER_BYTE 0, WUSER_WIDTH 0" *) output [39:0]M_AXI_CTRL_araddr;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL ARPROT" *) output [2:0]M_AXI_CTRL_arprot;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL ARREADY" *) input M_AXI_CTRL_arready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL ARVALID" *) output M_AXI_CTRL_arvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL AWADDR" *) output [39:0]M_AXI_CTRL_awaddr;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL AWPROT" *) output [2:0]M_AXI_CTRL_awprot;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL AWREADY" *) input M_AXI_CTRL_awready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL AWVALID" *) output M_AXI_CTRL_awvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL BREADY" *) output M_AXI_CTRL_bready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL BRESP" *) input [1:0]M_AXI_CTRL_bresp;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL BVALID" *) input M_AXI_CTRL_bvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL RDATA" *) input [31:0]M_AXI_CTRL_rdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL RREADY" *) output M_AXI_CTRL_rready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL RRESP" *) input [1:0]M_AXI_CTRL_rresp;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL RVALID" *) input M_AXI_CTRL_rvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL WDATA" *) output [31:0]M_AXI_CTRL_wdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL WREADY" *) input M_AXI_CTRL_wready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL WSTRB" *) output [3:0]M_AXI_CTRL_wstrb;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CTRL WVALID" *) output M_AXI_CTRL_wvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS_S2MM TDATA" *) (* X_INTERFACE_MODE = "Slave" *) (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME S_AXIS_S2MM, CLK_DOMAIN design_1_zynq_ultra_ps_e_0_0_pl_clk0, FREQ_HZ 100000000, HAS_TKEEP 1, HAS_TLAST 1, HAS_TREADY 1, HAS_TSTRB 0, INSERT_VIP 0, LAYERED_METADATA undef, PHASE 0.0, TDATA_NUM_BYTES 8, TDEST_WIDTH 0, TID_WIDTH 0, TUSER_WIDTH 0" *) input [63:0]S_AXIS_S2MM_tdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS_S2MM TKEEP" *) input [7:0]S_AXIS_S2MM_tkeep;
  (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS_S2MM TLAST" *) input S_AXIS_S2MM_tlast;
  (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS_S2MM TREADY" *) output S_AXIS_S2MM_tready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS_S2MM TVALID" *) input S_AXIS_S2MM_tvalid;
  (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 RST.DMA_BASE_RESETN RST" *) (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME RST.DMA_BASE_RESETN, INSERT_VIP 0, POLARITY ACTIVE_LOW" *) output [0:0]dma_base_resetn;
  (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 RST.DMA_RESETN RST" *) (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME RST.DMA_RESETN, INSERT_VIP 0, POLARITY ACTIVE_LOW" *) input dma_resetn;
  (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 CLK.PL_CLK CLK" *) (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME CLK.PL_CLK, ASSOCIATED_BUSIF M_AXIS_MM2S:S_AXIS_S2MM:M_AXI_CTRL, CLK_DOMAIN design_1_zynq_ultra_ps_e_0_0_pl_clk0, FREQ_HZ 100000000, FREQ_TOLERANCE_HZ 0, INSERT_VIP 0, PHASE 0.0" *) output pl_clk;
  (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 RST.PL_RESETN RST" *) (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME RST.PL_RESETN, INSERT_VIP 0, POLARITY ACTIVE_LOW" *) output pl_resetn;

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
  wire [9:0]phase1_axi_smc_M01_AXI_ARADDR;
  wire phase1_axi_smc_M01_AXI_ARREADY;
  wire phase1_axi_smc_M01_AXI_ARVALID;
  wire [9:0]phase1_axi_smc_M01_AXI_AWADDR;
  wire phase1_axi_smc_M01_AXI_AWREADY;
  wire phase1_axi_smc_M01_AXI_AWVALID;
  wire phase1_axi_smc_M01_AXI_BREADY;
  wire [1:0]phase1_axi_smc_M01_AXI_BRESP;
  wire phase1_axi_smc_M01_AXI_BVALID;
  wire [31:0]phase1_axi_smc_M01_AXI_RDATA;
  wire phase1_axi_smc_M01_AXI_RREADY;
  wire [1:0]phase1_axi_smc_M01_AXI_RRESP;
  wire phase1_axi_smc_M01_AXI_RVALID;
  wire [31:0]phase1_axi_smc_M01_AXI_WDATA;
  wire phase1_axi_smc_M01_AXI_WREADY;
  wire phase1_axi_smc_M01_AXI_WVALID;
  wire [0:0]phase1_rst_interconnect_aresetn;
  wire [31:0]phase2_axi_dma_M_AXI_MM2S_ARADDR;
  wire [1:0]phase2_axi_dma_M_AXI_MM2S_ARBURST;
  wire [3:0]phase2_axi_dma_M_AXI_MM2S_ARCACHE;
  wire [7:0]phase2_axi_dma_M_AXI_MM2S_ARLEN;
  wire [2:0]phase2_axi_dma_M_AXI_MM2S_ARPROT;
  wire phase2_axi_dma_M_AXI_MM2S_ARREADY;
  wire [2:0]phase2_axi_dma_M_AXI_MM2S_ARSIZE;
  wire phase2_axi_dma_M_AXI_MM2S_ARVALID;
  wire [63:0]phase2_axi_dma_M_AXI_MM2S_RDATA;
  wire phase2_axi_dma_M_AXI_MM2S_RLAST;
  wire phase2_axi_dma_M_AXI_MM2S_RREADY;
  wire [1:0]phase2_axi_dma_M_AXI_MM2S_RRESP;
  wire phase2_axi_dma_M_AXI_MM2S_RVALID;
  wire [31:0]phase2_axi_dma_M_AXI_S2MM_AWADDR;
  wire [1:0]phase2_axi_dma_M_AXI_S2MM_AWBURST;
  wire [3:0]phase2_axi_dma_M_AXI_S2MM_AWCACHE;
  wire [7:0]phase2_axi_dma_M_AXI_S2MM_AWLEN;
  wire [2:0]phase2_axi_dma_M_AXI_S2MM_AWPROT;
  wire phase2_axi_dma_M_AXI_S2MM_AWREADY;
  wire [2:0]phase2_axi_dma_M_AXI_S2MM_AWSIZE;
  wire phase2_axi_dma_M_AXI_S2MM_AWVALID;
  wire phase2_axi_dma_M_AXI_S2MM_BREADY;
  wire [1:0]phase2_axi_dma_M_AXI_S2MM_BRESP;
  wire phase2_axi_dma_M_AXI_S2MM_BVALID;
  wire [63:0]phase2_axi_dma_M_AXI_S2MM_WDATA;
  wire phase2_axi_dma_M_AXI_S2MM_WLAST;
  wire phase2_axi_dma_M_AXI_S2MM_WREADY;
  wire [7:0]phase2_axi_dma_M_AXI_S2MM_WSTRB;
  wire phase2_axi_dma_M_AXI_S2MM_WVALID;
  wire phase2_axi_dma_mm2s_introut;
  wire phase2_axi_dma_s2mm_introut;
  wire [1:0]phase2_irq_concat_dout;
  wire [48:0]phase2_mem_smc_M00_AXI_ARADDR;
  wire [1:0]phase2_mem_smc_M00_AXI_ARBURST;
  wire [3:0]phase2_mem_smc_M00_AXI_ARCACHE;
  wire [7:0]phase2_mem_smc_M00_AXI_ARLEN;
  wire [0:0]phase2_mem_smc_M00_AXI_ARLOCK;
  wire [2:0]phase2_mem_smc_M00_AXI_ARPROT;
  wire [3:0]phase2_mem_smc_M00_AXI_ARQOS;
  wire phase2_mem_smc_M00_AXI_ARREADY;
  wire [2:0]phase2_mem_smc_M00_AXI_ARSIZE;
  wire phase2_mem_smc_M00_AXI_ARVALID;
  wire [48:0]phase2_mem_smc_M00_AXI_AWADDR;
  wire [1:0]phase2_mem_smc_M00_AXI_AWBURST;
  wire [3:0]phase2_mem_smc_M00_AXI_AWCACHE;
  wire [7:0]phase2_mem_smc_M00_AXI_AWLEN;
  wire [0:0]phase2_mem_smc_M00_AXI_AWLOCK;
  wire [2:0]phase2_mem_smc_M00_AXI_AWPROT;
  wire [3:0]phase2_mem_smc_M00_AXI_AWQOS;
  wire phase2_mem_smc_M00_AXI_AWREADY;
  wire [2:0]phase2_mem_smc_M00_AXI_AWSIZE;
  wire phase2_mem_smc_M00_AXI_AWVALID;
  wire phase2_mem_smc_M00_AXI_BREADY;
  wire [1:0]phase2_mem_smc_M00_AXI_BRESP;
  wire phase2_mem_smc_M00_AXI_BVALID;
  wire [127:0]phase2_mem_smc_M00_AXI_RDATA;
  wire phase2_mem_smc_M00_AXI_RLAST;
  wire phase2_mem_smc_M00_AXI_RREADY;
  wire [1:0]phase2_mem_smc_M00_AXI_RRESP;
  wire phase2_mem_smc_M00_AXI_RVALID;
  wire [127:0]phase2_mem_smc_M00_AXI_WDATA;
  wire phase2_mem_smc_M00_AXI_WLAST;
  wire phase2_mem_smc_M00_AXI_WREADY;
  wire [15:0]phase2_mem_smc_M00_AXI_WSTRB;
  wire phase2_mem_smc_M00_AXI_WVALID;
  wire pl_clk;
  wire pl_resetn;
  wire [39:0]zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARADDR;
  wire [1:0]zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARBURST;
  wire [3:0]zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARCACHE;
  wire [15:0]zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARID;
  wire [7:0]zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARLEN;
  wire zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARLOCK;
  wire [2:0]zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARPROT;
  wire [3:0]zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARQOS;
  wire zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARREADY;
  wire [2:0]zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARSIZE;
  wire [15:0]zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARUSER;
  wire zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARVALID;
  wire [39:0]zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWADDR;
  wire [1:0]zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWBURST;
  wire [3:0]zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWCACHE;
  wire [15:0]zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWID;
  wire [7:0]zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWLEN;
  wire zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWLOCK;
  wire [2:0]zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWPROT;
  wire [3:0]zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWQOS;
  wire zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWREADY;
  wire [2:0]zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWSIZE;
  wire [15:0]zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWUSER;
  wire zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWVALID;
  wire [15:0]zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_BID;
  wire zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_BREADY;
  wire [1:0]zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_BRESP;
  wire zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_BVALID;
  wire [31:0]zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_RDATA;
  wire [15:0]zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_RID;
  wire zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_RLAST;
  wire zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_RREADY;
  wire [1:0]zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_RRESP;
  wire zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_RVALID;
  wire [31:0]zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_WDATA;
  wire zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_WLAST;
  wire zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_WREADY;
  wire [3:0]zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_WSTRB;
  wire zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_WVALID;

  design_1_phase1_axi_smc_4 phase1_axi_smc
       (.M00_AXI_araddr(M_AXI_CTRL_araddr),
        .M00_AXI_arprot(M_AXI_CTRL_arprot),
        .M00_AXI_arready(M_AXI_CTRL_arready),
        .M00_AXI_arvalid(M_AXI_CTRL_arvalid),
        .M00_AXI_awaddr(M_AXI_CTRL_awaddr),
        .M00_AXI_awprot(M_AXI_CTRL_awprot),
        .M00_AXI_awready(M_AXI_CTRL_awready),
        .M00_AXI_awvalid(M_AXI_CTRL_awvalid),
        .M00_AXI_bready(M_AXI_CTRL_bready),
        .M00_AXI_bresp(M_AXI_CTRL_bresp),
        .M00_AXI_bvalid(M_AXI_CTRL_bvalid),
        .M00_AXI_rdata(M_AXI_CTRL_rdata),
        .M00_AXI_rready(M_AXI_CTRL_rready),
        .M00_AXI_rresp(M_AXI_CTRL_rresp),
        .M00_AXI_rvalid(M_AXI_CTRL_rvalid),
        .M00_AXI_wdata(M_AXI_CTRL_wdata),
        .M00_AXI_wready(M_AXI_CTRL_wready),
        .M00_AXI_wstrb(M_AXI_CTRL_wstrb),
        .M00_AXI_wvalid(M_AXI_CTRL_wvalid),
        .M01_AXI_araddr(phase1_axi_smc_M01_AXI_ARADDR),
        .M01_AXI_arready(phase1_axi_smc_M01_AXI_ARREADY),
        .M01_AXI_arvalid(phase1_axi_smc_M01_AXI_ARVALID),
        .M01_AXI_awaddr(phase1_axi_smc_M01_AXI_AWADDR),
        .M01_AXI_awready(phase1_axi_smc_M01_AXI_AWREADY),
        .M01_AXI_awvalid(phase1_axi_smc_M01_AXI_AWVALID),
        .M01_AXI_bready(phase1_axi_smc_M01_AXI_BREADY),
        .M01_AXI_bresp(phase1_axi_smc_M01_AXI_BRESP),
        .M01_AXI_bvalid(phase1_axi_smc_M01_AXI_BVALID),
        .M01_AXI_rdata(phase1_axi_smc_M01_AXI_RDATA),
        .M01_AXI_rready(phase1_axi_smc_M01_AXI_RREADY),
        .M01_AXI_rresp(phase1_axi_smc_M01_AXI_RRESP),
        .M01_AXI_rvalid(phase1_axi_smc_M01_AXI_RVALID),
        .M01_AXI_wdata(phase1_axi_smc_M01_AXI_WDATA),
        .M01_AXI_wready(phase1_axi_smc_M01_AXI_WREADY),
        .M01_AXI_wvalid(phase1_axi_smc_M01_AXI_WVALID),
        .S00_AXI_araddr(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARADDR),
        .S00_AXI_arburst(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARBURST),
        .S00_AXI_arcache(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARCACHE),
        .S00_AXI_arid(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARID),
        .S00_AXI_arlen(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARLEN),
        .S00_AXI_arlock(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARLOCK),
        .S00_AXI_arprot(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARPROT),
        .S00_AXI_arqos(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARQOS),
        .S00_AXI_arready(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARREADY),
        .S00_AXI_arsize(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARSIZE),
        .S00_AXI_aruser(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARUSER),
        .S00_AXI_arvalid(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARVALID),
        .S00_AXI_awaddr(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWADDR),
        .S00_AXI_awburst(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWBURST),
        .S00_AXI_awcache(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWCACHE),
        .S00_AXI_awid(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWID),
        .S00_AXI_awlen(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWLEN),
        .S00_AXI_awlock(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWLOCK),
        .S00_AXI_awprot(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWPROT),
        .S00_AXI_awqos(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWQOS),
        .S00_AXI_awready(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWREADY),
        .S00_AXI_awsize(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWSIZE),
        .S00_AXI_awuser(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWUSER),
        .S00_AXI_awvalid(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWVALID),
        .S00_AXI_bid(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_BID),
        .S00_AXI_bready(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_BREADY),
        .S00_AXI_bresp(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_BRESP),
        .S00_AXI_bvalid(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_BVALID),
        .S00_AXI_rdata(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_RDATA),
        .S00_AXI_rid(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_RID),
        .S00_AXI_rlast(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_RLAST),
        .S00_AXI_rready(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_RREADY),
        .S00_AXI_rresp(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_RRESP),
        .S00_AXI_rvalid(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_RVALID),
        .S00_AXI_wdata(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_WDATA),
        .S00_AXI_wlast(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_WLAST),
        .S00_AXI_wready(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_WREADY),
        .S00_AXI_wstrb(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_WSTRB),
        .S00_AXI_wvalid(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_WVALID),
        .aclk(pl_clk),
        .aresetn(phase1_rst_interconnect_aresetn));
  design_1_phase1_rst_3 phase1_rst
       (.aux_reset_in(1'b1),
        .dcm_locked(1'b1),
        .ext_reset_in(pl_resetn),
        .interconnect_aresetn(phase1_rst_interconnect_aresetn),
        .mb_debug_sys_rst(1'b0),
        .peripheral_aresetn(dma_base_resetn),
        .slowest_sync_clk(pl_clk));
  design_1_phase2_axi_dma_0 phase2_axi_dma
       (.axi_resetn(dma_resetn),
        .m_axi_mm2s_aclk(pl_clk),
        .m_axi_mm2s_araddr(phase2_axi_dma_M_AXI_MM2S_ARADDR),
        .m_axi_mm2s_arburst(phase2_axi_dma_M_AXI_MM2S_ARBURST),
        .m_axi_mm2s_arcache(phase2_axi_dma_M_AXI_MM2S_ARCACHE),
        .m_axi_mm2s_arlen(phase2_axi_dma_M_AXI_MM2S_ARLEN),
        .m_axi_mm2s_arprot(phase2_axi_dma_M_AXI_MM2S_ARPROT),
        .m_axi_mm2s_arready(phase2_axi_dma_M_AXI_MM2S_ARREADY),
        .m_axi_mm2s_arsize(phase2_axi_dma_M_AXI_MM2S_ARSIZE),
        .m_axi_mm2s_arvalid(phase2_axi_dma_M_AXI_MM2S_ARVALID),
        .m_axi_mm2s_rdata(phase2_axi_dma_M_AXI_MM2S_RDATA),
        .m_axi_mm2s_rlast(phase2_axi_dma_M_AXI_MM2S_RLAST),
        .m_axi_mm2s_rready(phase2_axi_dma_M_AXI_MM2S_RREADY),
        .m_axi_mm2s_rresp(phase2_axi_dma_M_AXI_MM2S_RRESP),
        .m_axi_mm2s_rvalid(phase2_axi_dma_M_AXI_MM2S_RVALID),
        .m_axi_s2mm_aclk(pl_clk),
        .m_axi_s2mm_awaddr(phase2_axi_dma_M_AXI_S2MM_AWADDR),
        .m_axi_s2mm_awburst(phase2_axi_dma_M_AXI_S2MM_AWBURST),
        .m_axi_s2mm_awcache(phase2_axi_dma_M_AXI_S2MM_AWCACHE),
        .m_axi_s2mm_awlen(phase2_axi_dma_M_AXI_S2MM_AWLEN),
        .m_axi_s2mm_awprot(phase2_axi_dma_M_AXI_S2MM_AWPROT),
        .m_axi_s2mm_awready(phase2_axi_dma_M_AXI_S2MM_AWREADY),
        .m_axi_s2mm_awsize(phase2_axi_dma_M_AXI_S2MM_AWSIZE),
        .m_axi_s2mm_awvalid(phase2_axi_dma_M_AXI_S2MM_AWVALID),
        .m_axi_s2mm_bready(phase2_axi_dma_M_AXI_S2MM_BREADY),
        .m_axi_s2mm_bresp(phase2_axi_dma_M_AXI_S2MM_BRESP),
        .m_axi_s2mm_bvalid(phase2_axi_dma_M_AXI_S2MM_BVALID),
        .m_axi_s2mm_wdata(phase2_axi_dma_M_AXI_S2MM_WDATA),
        .m_axi_s2mm_wlast(phase2_axi_dma_M_AXI_S2MM_WLAST),
        .m_axi_s2mm_wready(phase2_axi_dma_M_AXI_S2MM_WREADY),
        .m_axi_s2mm_wstrb(phase2_axi_dma_M_AXI_S2MM_WSTRB),
        .m_axi_s2mm_wvalid(phase2_axi_dma_M_AXI_S2MM_WVALID),
        .m_axis_mm2s_tdata(M_AXIS_MM2S_tdata),
        .m_axis_mm2s_tkeep(M_AXIS_MM2S_tkeep),
        .m_axis_mm2s_tlast(M_AXIS_MM2S_tlast),
        .m_axis_mm2s_tready(M_AXIS_MM2S_tready),
        .m_axis_mm2s_tvalid(M_AXIS_MM2S_tvalid),
        .mm2s_introut(phase2_axi_dma_mm2s_introut),
        .s2mm_introut(phase2_axi_dma_s2mm_introut),
        .s_axi_lite_aclk(pl_clk),
        .s_axi_lite_araddr(phase1_axi_smc_M01_AXI_ARADDR),
        .s_axi_lite_arready(phase1_axi_smc_M01_AXI_ARREADY),
        .s_axi_lite_arvalid(phase1_axi_smc_M01_AXI_ARVALID),
        .s_axi_lite_awaddr(phase1_axi_smc_M01_AXI_AWADDR),
        .s_axi_lite_awready(phase1_axi_smc_M01_AXI_AWREADY),
        .s_axi_lite_awvalid(phase1_axi_smc_M01_AXI_AWVALID),
        .s_axi_lite_bready(phase1_axi_smc_M01_AXI_BREADY),
        .s_axi_lite_bresp(phase1_axi_smc_M01_AXI_BRESP),
        .s_axi_lite_bvalid(phase1_axi_smc_M01_AXI_BVALID),
        .s_axi_lite_rdata(phase1_axi_smc_M01_AXI_RDATA),
        .s_axi_lite_rready(phase1_axi_smc_M01_AXI_RREADY),
        .s_axi_lite_rresp(phase1_axi_smc_M01_AXI_RRESP),
        .s_axi_lite_rvalid(phase1_axi_smc_M01_AXI_RVALID),
        .s_axi_lite_wdata(phase1_axi_smc_M01_AXI_WDATA),
        .s_axi_lite_wready(phase1_axi_smc_M01_AXI_WREADY),
        .s_axi_lite_wvalid(phase1_axi_smc_M01_AXI_WVALID),
        .s_axis_s2mm_tdata(S_AXIS_S2MM_tdata),
        .s_axis_s2mm_tkeep(S_AXIS_S2MM_tkeep),
        .s_axis_s2mm_tlast(S_AXIS_S2MM_tlast),
        .s_axis_s2mm_tready(S_AXIS_S2MM_tready),
        .s_axis_s2mm_tvalid(S_AXIS_S2MM_tvalid));
  design_1_phase2_irq_concat_3 phase2_irq_concat
       (.In0(phase2_axi_dma_mm2s_introut),
        .In1(phase2_axi_dma_s2mm_introut),
        .dout(phase2_irq_concat_dout));
  design_1_phase2_mem_smc_0 phase2_mem_smc
       (.M00_AXI_araddr(phase2_mem_smc_M00_AXI_ARADDR),
        .M00_AXI_arburst(phase2_mem_smc_M00_AXI_ARBURST),
        .M00_AXI_arcache(phase2_mem_smc_M00_AXI_ARCACHE),
        .M00_AXI_arlen(phase2_mem_smc_M00_AXI_ARLEN),
        .M00_AXI_arlock(phase2_mem_smc_M00_AXI_ARLOCK),
        .M00_AXI_arprot(phase2_mem_smc_M00_AXI_ARPROT),
        .M00_AXI_arqos(phase2_mem_smc_M00_AXI_ARQOS),
        .M00_AXI_arready(phase2_mem_smc_M00_AXI_ARREADY),
        .M00_AXI_arsize(phase2_mem_smc_M00_AXI_ARSIZE),
        .M00_AXI_arvalid(phase2_mem_smc_M00_AXI_ARVALID),
        .M00_AXI_awaddr(phase2_mem_smc_M00_AXI_AWADDR),
        .M00_AXI_awburst(phase2_mem_smc_M00_AXI_AWBURST),
        .M00_AXI_awcache(phase2_mem_smc_M00_AXI_AWCACHE),
        .M00_AXI_awlen(phase2_mem_smc_M00_AXI_AWLEN),
        .M00_AXI_awlock(phase2_mem_smc_M00_AXI_AWLOCK),
        .M00_AXI_awprot(phase2_mem_smc_M00_AXI_AWPROT),
        .M00_AXI_awqos(phase2_mem_smc_M00_AXI_AWQOS),
        .M00_AXI_awready(phase2_mem_smc_M00_AXI_AWREADY),
        .M00_AXI_awsize(phase2_mem_smc_M00_AXI_AWSIZE),
        .M00_AXI_awvalid(phase2_mem_smc_M00_AXI_AWVALID),
        .M00_AXI_bready(phase2_mem_smc_M00_AXI_BREADY),
        .M00_AXI_bresp(phase2_mem_smc_M00_AXI_BRESP),
        .M00_AXI_bvalid(phase2_mem_smc_M00_AXI_BVALID),
        .M00_AXI_rdata(phase2_mem_smc_M00_AXI_RDATA),
        .M00_AXI_rlast(phase2_mem_smc_M00_AXI_RLAST),
        .M00_AXI_rready(phase2_mem_smc_M00_AXI_RREADY),
        .M00_AXI_rresp(phase2_mem_smc_M00_AXI_RRESP),
        .M00_AXI_rvalid(phase2_mem_smc_M00_AXI_RVALID),
        .M00_AXI_wdata(phase2_mem_smc_M00_AXI_WDATA),
        .M00_AXI_wlast(phase2_mem_smc_M00_AXI_WLAST),
        .M00_AXI_wready(phase2_mem_smc_M00_AXI_WREADY),
        .M00_AXI_wstrb(phase2_mem_smc_M00_AXI_WSTRB),
        .M00_AXI_wvalid(phase2_mem_smc_M00_AXI_WVALID),
        .S00_AXI_araddr(phase2_axi_dma_M_AXI_MM2S_ARADDR),
        .S00_AXI_arburst(phase2_axi_dma_M_AXI_MM2S_ARBURST),
        .S00_AXI_arcache(phase2_axi_dma_M_AXI_MM2S_ARCACHE),
        .S00_AXI_arlen(phase2_axi_dma_M_AXI_MM2S_ARLEN),
        .S00_AXI_arlock(1'b0),
        .S00_AXI_arprot(phase2_axi_dma_M_AXI_MM2S_ARPROT),
        .S00_AXI_arqos({1'b0,1'b0,1'b0,1'b0}),
        .S00_AXI_arready(phase2_axi_dma_M_AXI_MM2S_ARREADY),
        .S00_AXI_arsize(phase2_axi_dma_M_AXI_MM2S_ARSIZE),
        .S00_AXI_arvalid(phase2_axi_dma_M_AXI_MM2S_ARVALID),
        .S00_AXI_rdata(phase2_axi_dma_M_AXI_MM2S_RDATA),
        .S00_AXI_rlast(phase2_axi_dma_M_AXI_MM2S_RLAST),
        .S00_AXI_rready(phase2_axi_dma_M_AXI_MM2S_RREADY),
        .S00_AXI_rresp(phase2_axi_dma_M_AXI_MM2S_RRESP),
        .S00_AXI_rvalid(phase2_axi_dma_M_AXI_MM2S_RVALID),
        .S01_AXI_awaddr(phase2_axi_dma_M_AXI_S2MM_AWADDR),
        .S01_AXI_awburst(phase2_axi_dma_M_AXI_S2MM_AWBURST),
        .S01_AXI_awcache(phase2_axi_dma_M_AXI_S2MM_AWCACHE),
        .S01_AXI_awlen(phase2_axi_dma_M_AXI_S2MM_AWLEN),
        .S01_AXI_awlock(1'b0),
        .S01_AXI_awprot(phase2_axi_dma_M_AXI_S2MM_AWPROT),
        .S01_AXI_awqos({1'b0,1'b0,1'b0,1'b0}),
        .S01_AXI_awready(phase2_axi_dma_M_AXI_S2MM_AWREADY),
        .S01_AXI_awsize(phase2_axi_dma_M_AXI_S2MM_AWSIZE),
        .S01_AXI_awvalid(phase2_axi_dma_M_AXI_S2MM_AWVALID),
        .S01_AXI_bready(phase2_axi_dma_M_AXI_S2MM_BREADY),
        .S01_AXI_bresp(phase2_axi_dma_M_AXI_S2MM_BRESP),
        .S01_AXI_bvalid(phase2_axi_dma_M_AXI_S2MM_BVALID),
        .S01_AXI_wdata(phase2_axi_dma_M_AXI_S2MM_WDATA),
        .S01_AXI_wlast(phase2_axi_dma_M_AXI_S2MM_WLAST),
        .S01_AXI_wready(phase2_axi_dma_M_AXI_S2MM_WREADY),
        .S01_AXI_wstrb(phase2_axi_dma_M_AXI_S2MM_WSTRB),
        .S01_AXI_wvalid(phase2_axi_dma_M_AXI_S2MM_WVALID),
        .aclk(pl_clk),
        .aresetn(phase1_rst_interconnect_aresetn));
  design_1_zynq_ultra_ps_e_0_0 zynq_ultra_ps_e_0
       (.maxigp0_araddr(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARADDR),
        .maxigp0_arburst(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARBURST),
        .maxigp0_arcache(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARCACHE),
        .maxigp0_arid(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARID),
        .maxigp0_arlen(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARLEN),
        .maxigp0_arlock(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARLOCK),
        .maxigp0_arprot(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARPROT),
        .maxigp0_arqos(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARQOS),
        .maxigp0_arready(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARREADY),
        .maxigp0_arsize(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARSIZE),
        .maxigp0_aruser(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARUSER),
        .maxigp0_arvalid(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_ARVALID),
        .maxigp0_awaddr(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWADDR),
        .maxigp0_awburst(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWBURST),
        .maxigp0_awcache(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWCACHE),
        .maxigp0_awid(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWID),
        .maxigp0_awlen(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWLEN),
        .maxigp0_awlock(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWLOCK),
        .maxigp0_awprot(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWPROT),
        .maxigp0_awqos(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWQOS),
        .maxigp0_awready(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWREADY),
        .maxigp0_awsize(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWSIZE),
        .maxigp0_awuser(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWUSER),
        .maxigp0_awvalid(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_AWVALID),
        .maxigp0_bid(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_BID),
        .maxigp0_bready(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_BREADY),
        .maxigp0_bresp(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_BRESP),
        .maxigp0_bvalid(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_BVALID),
        .maxigp0_rdata(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_RDATA),
        .maxigp0_rid(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_RID),
        .maxigp0_rlast(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_RLAST),
        .maxigp0_rready(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_RREADY),
        .maxigp0_rresp(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_RRESP),
        .maxigp0_rvalid(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_RVALID),
        .maxigp0_wdata(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_WDATA),
        .maxigp0_wlast(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_WLAST),
        .maxigp0_wready(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_WREADY),
        .maxigp0_wstrb(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_WSTRB),
        .maxigp0_wvalid(zynq_ultra_ps_e_0_M_AXI_HPM0_FPD_WVALID),
        .maxihpm0_fpd_aclk(pl_clk),
        .pl_clk0(pl_clk),
        .pl_ps_irq0(phase2_irq_concat_dout),
        .pl_resetn0(pl_resetn),
        .saxigp2_araddr(phase2_mem_smc_M00_AXI_ARADDR),
        .saxigp2_arburst(phase2_mem_smc_M00_AXI_ARBURST),
        .saxigp2_arcache(phase2_mem_smc_M00_AXI_ARCACHE),
        .saxigp2_arid({1'b0,1'b0,1'b0,1'b0,1'b0,1'b0}),
        .saxigp2_arlen(phase2_mem_smc_M00_AXI_ARLEN),
        .saxigp2_arlock(phase2_mem_smc_M00_AXI_ARLOCK),
        .saxigp2_arprot(phase2_mem_smc_M00_AXI_ARPROT),
        .saxigp2_arqos(phase2_mem_smc_M00_AXI_ARQOS),
        .saxigp2_arready(phase2_mem_smc_M00_AXI_ARREADY),
        .saxigp2_arsize(phase2_mem_smc_M00_AXI_ARSIZE),
        .saxigp2_aruser(1'b0),
        .saxigp2_arvalid(phase2_mem_smc_M00_AXI_ARVALID),
        .saxigp2_awaddr(phase2_mem_smc_M00_AXI_AWADDR),
        .saxigp2_awburst(phase2_mem_smc_M00_AXI_AWBURST),
        .saxigp2_awcache(phase2_mem_smc_M00_AXI_AWCACHE),
        .saxigp2_awid({1'b0,1'b0,1'b0,1'b0,1'b0,1'b0}),
        .saxigp2_awlen(phase2_mem_smc_M00_AXI_AWLEN),
        .saxigp2_awlock(phase2_mem_smc_M00_AXI_AWLOCK),
        .saxigp2_awprot(phase2_mem_smc_M00_AXI_AWPROT),
        .saxigp2_awqos(phase2_mem_smc_M00_AXI_AWQOS),
        .saxigp2_awready(phase2_mem_smc_M00_AXI_AWREADY),
        .saxigp2_awsize(phase2_mem_smc_M00_AXI_AWSIZE),
        .saxigp2_awuser(1'b0),
        .saxigp2_awvalid(phase2_mem_smc_M00_AXI_AWVALID),
        .saxigp2_bready(phase2_mem_smc_M00_AXI_BREADY),
        .saxigp2_bresp(phase2_mem_smc_M00_AXI_BRESP),
        .saxigp2_bvalid(phase2_mem_smc_M00_AXI_BVALID),
        .saxigp2_rdata(phase2_mem_smc_M00_AXI_RDATA),
        .saxigp2_rlast(phase2_mem_smc_M00_AXI_RLAST),
        .saxigp2_rready(phase2_mem_smc_M00_AXI_RREADY),
        .saxigp2_rresp(phase2_mem_smc_M00_AXI_RRESP),
        .saxigp2_rvalid(phase2_mem_smc_M00_AXI_RVALID),
        .saxigp2_wdata(phase2_mem_smc_M00_AXI_WDATA),
        .saxigp2_wlast(phase2_mem_smc_M00_AXI_WLAST),
        .saxigp2_wready(phase2_mem_smc_M00_AXI_WREADY),
        .saxigp2_wstrb(phase2_mem_smc_M00_AXI_WSTRB),
        .saxigp2_wvalid(phase2_mem_smc_M00_AXI_WVALID),
        .saxihp0_fpd_aclk(pl_clk));
endmodule
