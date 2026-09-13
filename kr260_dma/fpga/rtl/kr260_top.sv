`timescale 1ns/1ps
// KR260 MCDMA 2-channel audio player, based on the Hackster.io tutorial
// "Using MCDMA from Linux on Kria KR260" (kr260_dma/reference/): PS8 ->
// AXI MCDMA (2 MM2S channels) -> per-channel I2S output on 2x Pmod I2S2
// (PMOD1/PMOD2), plus a small BRAM "audiocontroller" at 0x90050000 for
// software next-track/stop control (see sw/audioplayer_c.c).
//
// The tutorial's own custom "AXIS_I2S" IP and its exact
// MCDMA/Subset-Converter/FIR-Compiler configuration aren't available (its
// article's screenshots are undecodable AVIFs, and its RTL was never
// published) -- this reuses i2s2_axis_engine.sv (the fxlms project's own
// proven AXI4-Stream-to-I2S engine, ported originally from Digilent's
// Pmod-I2S2 reference design) instead, and skips the FIR filter path
// (its wiring was never described in prose either, only in that
// unreadable screenshot).
module kr260_top (
  // External 25MHz oscillator, pin C3 -- confirmed against the sibling
  // KR260 project at /data/xgspon/olt-2-onu-sim/ (clock.xdc/pinout.xdc),
  // which feeds this same board pin directly into a clk_wiz MMCM rather
  // than deriving a clock from the PS. Used here in place of a second PS
  // clock (PSU__FPGA_PL1), whose discrete divider granularity couldn't
  // reach 24.576MHz precisely (closest achievable was 24.39MHz, ~0.76%
  // off 48kHz); a fabric MMCM from this 25MHz input reaches 24.575848MHz,
  // ~0.0002% off.
  input  wire clk_25m,

  output wire fan_en_b,

  output wire ch0_i2s_mclk,
  output wire ch0_i2s_lrck,
  output wire ch0_i2s_sclk,
  output wire ch0_i2s_sd,

  output wire ch1_i2s_mclk,
  output wire ch1_i2s_lrck,
  output wire ch1_i2s_sclk,
  output wire ch1_i2s_sd
);
  wire pl_clk, pl_resetn;
  wire peripheral_aresetn_100;

  wire [31:0] mm2s_tdata;
  wire [3:0]  mm2s_tdest;
  wire [7:0]  mm2s_tid;
  wire [3:0]  mm2s_tkeep;
  wire        mm2s_tlast, mm2s_tvalid, mm2s_tready;
  wire [15:0] mm2s_tuser;

  kria_starter_kit bd_i (
    .M_AXIS_MM2S_tdata  (mm2s_tdata),
    .M_AXIS_MM2S_tdest  (mm2s_tdest),
    .M_AXIS_MM2S_tid    (mm2s_tid),
    .M_AXIS_MM2S_tkeep  (mm2s_tkeep),
    .M_AXIS_MM2S_tlast  (mm2s_tlast),
    .M_AXIS_MM2S_tready (mm2s_tready),
    .M_AXIS_MM2S_tuser  (mm2s_tuser),
    .M_AXIS_MM2S_tvalid (mm2s_tvalid),
    .fan_en_b               (fan_en_b),
    .peripheral_aresetn_100 (peripheral_aresetn_100),
    .pl_clk                 (pl_clk),
    .pl_resetn              (pl_resetn)
  );

  // mclk domain: a fabric MMCM fed by the external 25MHz oscillator,
  // reset by pl_resetn (asynchronous assert, matching every other reset
  // source in this design) with its own 2-flop synchronizer, gated by
  // the MMCM's own lock -- mirroring the fxlms project's
  // clk_wiz_loopback_inst/axis_resetn pattern exactly.
  wire mclk, mclk_locked;
  clk_wiz_audio clk_wiz_audio_inst (
    .mclk(mclk), .resetn(pl_resetn), .locked(mclk_locked), .clk_in1(clk_25m)
  );

  logic mclk_rst_n_sync1, mclk_rst_n_sync2;
  always_ff @(posedge mclk or negedge pl_resetn) begin
    if (!pl_resetn) begin
      mclk_rst_n_sync1 <= 1'b0;
      mclk_rst_n_sync2 <= 1'b0;
    end else begin
      mclk_rst_n_sync1 <= 1'b1;
      mclk_rst_n_sync2 <= mclk_rst_n_sync1;
    end
  end
  wire peripheral_aresetn_mclk = mclk_rst_n_sync2 && mclk_locked;

  // MCDMA's combined MM2S stream (pl_clk domain) -> 2 per-channel,
  // one-sample-per-beat streams (still pl_clk domain).
  wire [31:0] ch0_pl_tdata, ch1_pl_tdata;
  wire ch0_pl_tvalid, ch0_pl_tready, ch0_pl_tlast;
  wire ch1_pl_tvalid, ch1_pl_tready, ch1_pl_tlast;

  axis_mcdma_channel_split split_i (
    .aclk(pl_clk), .aresetn(peripheral_aresetn_100),
    .s_axis_tdata(mm2s_tdata), .s_axis_tvalid(mm2s_tvalid), .s_axis_tready(mm2s_tready),
    .s_axis_tlast(mm2s_tlast), .s_axis_tdest(mm2s_tdest),
    .m0_axis_tdata(ch0_pl_tdata), .m0_axis_tvalid(ch0_pl_tvalid), .m0_axis_tready(ch0_pl_tready), .m0_axis_tlast(ch0_pl_tlast),
    .m1_axis_tdata(ch1_pl_tdata), .m1_axis_tvalid(ch1_pl_tvalid), .m1_axis_tready(ch1_pl_tready), .m1_axis_tlast(ch1_pl_tlast)
  );

  // pl_clk -> mclk (~24.576MHz) domain crossing, one per channel.
  wire [31:0] ch0_mclk_tdata, ch1_mclk_tdata;
  wire ch0_mclk_tvalid, ch0_mclk_tready, ch0_mclk_tlast;
  wire ch1_mclk_tvalid, ch1_mclk_tready, ch1_mclk_tlast;

  axis_cdc_fifo #(.WIDTH(32)) cdc0_i (
    .wr_clk(pl_clk), .wr_rst_n(peripheral_aresetn_100),
    .s_axis_tdata(ch0_pl_tdata), .s_axis_tlast(ch0_pl_tlast), .s_axis_tvalid(ch0_pl_tvalid), .s_axis_tready(ch0_pl_tready),
    .rd_clk(mclk), .rd_rst_n(peripheral_aresetn_mclk),
    .m_axis_tdata(ch0_mclk_tdata), .m_axis_tlast(ch0_mclk_tlast), .m_axis_tvalid(ch0_mclk_tvalid), .m_axis_tready(ch0_mclk_tready)
  );
  axis_cdc_fifo #(.WIDTH(32)) cdc1_i (
    .wr_clk(pl_clk), .wr_rst_n(peripheral_aresetn_100),
    .s_axis_tdata(ch1_pl_tdata), .s_axis_tlast(ch1_pl_tlast), .s_axis_tvalid(ch1_pl_tvalid), .s_axis_tready(ch1_pl_tready),
    .rd_clk(mclk), .rd_rst_n(peripheral_aresetn_mclk),
    .m_axis_tdata(ch1_mclk_tdata), .m_axis_tlast(ch1_mclk_tlast), .m_axis_tvalid(ch1_mclk_tvalid), .m_axis_tready(ch1_mclk_tready)
  );

  // Per-channel I2S output. Neither channel uses its RX (ADC) half --
  // audioplayer_c.c is playback-only (RX_CHANNEL_COUNT=0) -- so
  // rx_sdin is tied low and rx_axis_m_ready is tied high (accept and
  // discard).
  wire [31:0] ch0_rx_data, ch1_rx_data;
  wire ch0_rx_valid, ch1_rx_valid, ch0_rx_last, ch1_rx_last;

  i2s2_axis_engine i2s2_ch0 (
    .axis_clk(mclk), .axis_resetn(peripheral_aresetn_mclk),
    .tx_axis_s_data(ch0_mclk_tdata), .tx_axis_s_valid(ch0_mclk_tvalid),
    .tx_axis_s_ready(ch0_mclk_tready), .tx_axis_s_last(ch0_mclk_tlast),
    .rx_axis_m_data(ch0_rx_data), .rx_axis_m_valid(ch0_rx_valid),
    .rx_axis_m_ready(1'b1), .rx_axis_m_last(ch0_rx_last),
    .tx_mclk(ch0_i2s_mclk), .tx_lrck(ch0_i2s_lrck), .tx_sclk(ch0_i2s_sclk), .tx_sdout(ch0_i2s_sd),
    .rx_mclk(), .rx_lrck(), .rx_sclk(), .rx_sdin(1'b0)
  );
  i2s2_axis_engine i2s2_ch1 (
    .axis_clk(mclk), .axis_resetn(peripheral_aresetn_mclk),
    .tx_axis_s_data(ch1_mclk_tdata), .tx_axis_s_valid(ch1_mclk_tvalid),
    .tx_axis_s_ready(ch1_mclk_tready), .tx_axis_s_last(ch1_mclk_tlast),
    .rx_axis_m_data(ch1_rx_data), .rx_axis_m_valid(ch1_rx_valid),
    .rx_axis_m_ready(1'b1), .rx_axis_m_last(ch1_rx_last),
    .tx_mclk(ch1_i2s_mclk), .tx_lrck(ch1_i2s_lrck), .tx_sclk(ch1_i2s_sclk), .tx_sdout(ch1_i2s_sd),
    .rx_mclk(), .rx_lrck(), .rx_sclk(), .rx_sdin(1'b0)
  );

  // Debug-only: bisect the playback stall reported by
  // dma_audio_driver_c.ko (every DMA transfer times out with no
  // completion IRQ) by watching, on each side of the pl_clk->mclk CDC,
  // whether axi_mcdma_0 ever drives M_AXIS_MM2S at all, whether the
  // channel-split's per-channel handshakes ever go valid, and whether
  // clk_wiz_audio ever locks / the mclk domain ever leaves reset.
  ila_pl_clk ila_pl_clk_inst (
    .clk(pl_clk),
    .probe0(peripheral_aresetn_100),
    .probe1(mm2s_tvalid),
    .probe2(mm2s_tready),
    .probe3(mm2s_tdest),
    .probe4(ch0_pl_tvalid),
    .probe5(ch0_pl_tready),
    .probe6(ch1_pl_tvalid),
    .probe7(ch1_pl_tready)
  );

  ila_mclk ila_mclk_inst (
    .clk(mclk),
    .probe0(mclk_locked),
    .probe1(peripheral_aresetn_mclk),
    .probe2(ch0_mclk_tvalid),
    .probe3(ch0_mclk_tready),
    .probe4(ch1_mclk_tvalid),
    .probe5(ch1_mclk_tready)
  );
endmodule
