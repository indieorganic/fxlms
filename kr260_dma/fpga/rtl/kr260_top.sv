`timescale 1ns/1ps
// KR260 UIO-driven WAV playback/record, ported from fpga/audio_dma's proven
// zu15mini architecture (audio_mmcm/audio_clk_gen/i2s_rx/i2s_tx/
// audio_dac_cdc_upsample/i2s_playback_stream, all reused verbatim) instead
// of the earlier axi_mcdma + custom kernel-module design: a plain axi_dma
// (Simple/non-SG mode) is driven directly from userspace via UIO register
// access (matching sw/i2s_wav_tool.c's mm2s_transfer()/s2mm_transfer()), so
// no dmaengine/kernel driver is involved at all.
//
// One stereo Pmod-I2S2 board on PMOD1 (real stereo DAC+ADC on one I2S bus),
// not the two-separate-mono-codec layout the earlier kr260_dma design used
// -- matches the original zu15mini/Digilent reference exactly.
module kr260_top (
  // External 25MHz oscillator, pin C3 (see /data/xgspon/olt-2-onu-sim/'s
  // clock.xdc/pinout.xdc) -- used as the audio MMCM's reference instead of a
  // second PS clock, for the same reasons established in this project's
  // earlier axi_mcdma design (PS clock divider granularity too coarse to
  // reach the audio rate precisely).
  input  wire clk_25m,

  output wire fan_en_b,

  // Pmod I2S2 on PMOD1 -- pin1..4 (H12/E10/D10/C11) DAC, pin5..8
  // (B10/E12/D11/B11) ADC, per kr260_carrier board.xml.
  output wire i2s_dac_mclk,
  output wire i2s_dac_lrclk,
  output wire i2s_dac_bclk,
  output wire i2s_dac_sdata,

  output wire i2s_adc_mclk,
  output wire i2s_adc_lrclk,
  output wire i2s_adc_bclk,
  input  wire i2s_adc_sdata
);
  wire pl_clk, pl_resetn;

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

  // Control/status is a plain axi_gpio (dual-channel), not custom AXI4-Lite
  // RTL: a hand-written kr260_audio_ctrl_regs.sv hung the whole system on
  // real hardware on every single register access (confirmed, repeatedly,
  // to be specific to that RTL and not the UIO/bridging path itself -- an
  // isolation test swapping in a plain axi_gpio on the exact same
  // M_AXI_HPM0_FPD path worked immediately). GPIO ch1 (4-bit, all-output):
  // bit0 AUDIO_ENABLE, bit1 REPLAY_ENABLE, bit2 RECORD_ENABLE, bit3
  // DMA_RESET. GPIO2 ch2 (8-bit, all-input): bit0 audio_clk_locked, bit1
  // playback_fifo_overflow, bit2 playback_fifo_underflow, bit3
  // record_fifo_overflow, bit4 record_fifo_underflow, bits[7:5] unused.
  wire [3:0] gpio_ctrl_out;
  wire [7:0] gpio_status_in;

  kria_starter_kit bd_i (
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
    .gpio_ctrl_out   (gpio_ctrl_out),
    .gpio_status_in  (gpio_status_in),
    .fan_en_b               (fan_en_b),
    .pl_clk                 (pl_clk),
    .pl_resetn              (pl_resetn)
  );

  wire audio_enable  = gpio_ctrl_out[0];
  wire replay_enable = gpio_ctrl_out[1];
  wire record_enable = gpio_ctrl_out[2];
  wire dma_sw_reset  = gpio_ctrl_out[3];

  // This BD has no proc_sys_reset-derived peripheral reset port (unlike
  // the earlier axi_mcdma design's peripheral_aresetn_100) -- dma_reset_ctrl
  // already does its own clean synchronization on top of whatever it's
  // fed, so the PS's raw pl_resetn is enough of a base signal here.
  wire dma_resetn;
  dma_reset_ctrl dma_reset_ctrl_i (
    .clk(pl_clk), .base_resetn(pl_resetn),
    .reset_btn_n(1'b1), .sw_reset(dma_sw_reset),
    .dma_resetn(dma_resetn)
  );

  //-------------------------------------------------------------------------
  // Audio clock domain: one fabric MMCM from the external 25MHz oscillator,
  // two outputs at an exact 2:1 ratio (audio_clk ~24.576MHz RX,
  // audio_clk_tx ~49.152MHz TX), mirroring audio_mmcm.sv's clk_wiz_0
  // 2-output pattern but sourced from KR260's own oscillator instead of the
  // zu15mini board's 100MHz X6 differential clock. audio_clk_gen.sv derives
  // MCLK/BCLK/LRCLK (/4, /16, /1024) from each, giving RX LRCLK ~24kHz and
  // TX LRCLK ~48kHz -- audio_dac_cdc_upsample.sv relies on the exact 2:1
  // ratio to hold each RX sample for two TX frames.
  //-------------------------------------------------------------------------
  wire audio_clk, audio_clk_tx, audio_mmcm_locked;
  clk_wiz_audio clk_wiz_audio_inst (
    .audio_clk(audio_clk), .audio_clk_tx(audio_clk_tx),
    .resetn(pl_resetn), .locked(audio_mmcm_locked), .clk_in1(clk_25m)
  );

  logic audio_rst_n_sync1, audio_rst_n_sync2;
  always_ff @(posedge audio_clk or negedge dma_resetn) begin
    if (!dma_resetn) begin
      audio_rst_n_sync1 <= 1'b0; audio_rst_n_sync2 <= 1'b0;
    end else begin
      audio_rst_n_sync1 <= 1'b1; audio_rst_n_sync2 <= audio_rst_n_sync1;
    end
  end
  wire audio_rst_n = audio_rst_n_sync2;

  logic audio_enable_sync1, audio_enable_sync2;
  always_ff @(posedge audio_clk or negedge audio_rst_n) begin
    if (!audio_rst_n) begin
      audio_enable_sync1 <= 1'b0; audio_enable_sync2 <= 1'b0;
    end else begin
      audio_enable_sync1 <= audio_enable; audio_enable_sync2 <= audio_enable_sync1;
    end
  end
  wire audio_active_rst_n = audio_rst_n && audio_enable_sync2;

  logic audio_rst_n_tx_sync1, audio_rst_n_tx_sync2;
  always_ff @(posedge audio_clk_tx or negedge dma_resetn) begin
    if (!dma_resetn) begin
      audio_rst_n_tx_sync1 <= 1'b0; audio_rst_n_tx_sync2 <= 1'b0;
    end else begin
      audio_rst_n_tx_sync1 <= 1'b1; audio_rst_n_tx_sync2 <= audio_rst_n_tx_sync1;
    end
  end
  wire audio_rst_n_tx = audio_rst_n_tx_sync2;

  logic audio_enable_tx_sync1, audio_enable_tx_sync2;
  always_ff @(posedge audio_clk_tx or negedge audio_rst_n_tx) begin
    if (!audio_rst_n_tx) begin
      audio_enable_tx_sync1 <= 1'b0; audio_enable_tx_sync2 <= 1'b0;
    end else begin
      audio_enable_tx_sync1 <= audio_enable; audio_enable_tx_sync2 <= audio_enable_tx_sync1;
    end
  end
  wire audio_active_rst_n_tx = audio_rst_n_tx && audio_enable_tx_sync2;

  wire mclk, bclk, lrclk, bclk_rise_en, bclk_fall_en;
  wire [4:0] bit_pos;
  audio_clk_gen audio_clk_gen_rx (
    .audio_clk(audio_clk), .audio_rst_n(audio_active_rst_n),
    .mclk(mclk), .bclk(bclk), .lrclk(lrclk),
    .bclk_rise_en(bclk_rise_en), .bclk_fall_en(bclk_fall_en), .bit_pos(bit_pos)
  );

  wire mclk_tx, bclk_tx, lrclk_tx, bclk_rise_en_tx, bclk_fall_en_tx;
  wire [4:0] bit_pos_tx;
  audio_clk_gen audio_clk_gen_tx (
    .audio_clk(audio_clk_tx), .audio_rst_n(audio_active_rst_n_tx),
    .mclk(mclk_tx), .bclk(bclk_tx), .lrclk(lrclk_tx),
    .bclk_rise_en(bclk_rise_en_tx), .bclk_fall_en(bclk_fall_en_tx), .bit_pos(bit_pos_tx)
  );

  //-------------------------------------------------------------------------
  // Record path: I2S RX -> i2s_record_stream -> S2MM. No FxLMS core/no
  // channel processing -- raw {left,right} ADC frames, gated by
  // RECORD_ENABLE.
  //-------------------------------------------------------------------------
  wire signed [23:0] adc_left_q23, adc_right_q23;
  wire adc_frame_valid;
  i2s_rx #(.DW(24)) i2s_rx_i (
    .audio_clk(audio_clk), .audio_rst_n(audio_active_rst_n),
    .lrclk(lrclk), .bclk_rise_en(bclk_rise_en), .bit_pos(bit_pos),
    .sdata(i2s_adc_sdata),
    .adc_left_q23(adc_left_q23), .adc_right_q23(adc_right_q23), .frame_valid(adc_frame_valid)
  );

  wire record_fifo_overflow, record_fifo_underflow;
  i2s_record_stream #(.DW(24)) record_stream_i (
    .audio_clk(audio_clk), .audio_rst_n(audio_active_rst_n),
    .sample_left(adc_left_q23), .sample_right(adc_right_q23), .sample_valid(adc_frame_valid),
    .anc_active(1'b0),
    .clk(pl_clk), .rst_n(dma_resetn), .enable(record_enable),
    .m_tdata(dma_s2mm_tdata), .m_tvalid(dma_s2mm_tvalid), .m_tready(dma_s2mm_tready),
    .m_tlast(dma_s2mm_tlast),
    .fifo_overflow(record_fifo_overflow), .fifo_underflow(record_fifo_underflow)
  );
  assign dma_s2mm_tkeep = 8'hFF;

  //-------------------------------------------------------------------------
  // Playback path: MM2S -> i2s_playback_stream -> audio_dac_cdc_upsample
  // (24kHz RX rate -> 48kHz TX rate) -> i2s_tx.
  //-------------------------------------------------------------------------
  wire playback_active = replay_enable;
  wire signed [23:0] playback_left_q23, playback_right_q23;
  wire playback_sample_valid, playback_fifo_overflow, playback_fifo_underflow;

  wire audio_rx_frame_tick = audio_active_rst_n && bclk_fall_en && !lrclk && bit_pos == 0;
  i2s_playback_stream #(.DW(24)) playback_stream_i (
    .clk(pl_clk), .rst_n(dma_resetn), .enable(playback_active),
    .s_tdata(dma_mm2s_tdata), .s_tvalid(dma_mm2s_tvalid),
    .s_tready(dma_mm2s_tready), .audio_clk(audio_clk), .audio_rst_n(audio_active_rst_n),
    .frame_tick(audio_rx_frame_tick), .sample_left(playback_left_q23),
    .sample_right(playback_right_q23), .sample_valid(playback_sample_valid),
    .fifo_overflow(playback_fifo_overflow), .fifo_underflow(playback_fifo_underflow)
  );
  assign dma_mm2s_tkeep = 8'hFF;

  wire dac_tx_frame_tick = audio_active_rst_n_tx && bclk_fall_en_tx && !lrclk_tx && bit_pos_tx == 0;
  wire signed [23:0] dac_tx_left_q23, dac_tx_right_q23;
  wire dac_cdc_overflow, dac_cdc_underflow;
  audio_dac_cdc_upsample #(.DW(24)) dac_cdc_upsample_i (
    .wr_clk(audio_clk), .wr_rst_n(audio_active_rst_n),
    // Pushed every RX frame_tick regardless of playback_sample_valid,
    // exactly like the zu15mini original's dac_rx_left/right_q23 (there it
    // falls back to the ANC output when not playing; here it falls back to
    // i2s_playback_stream's own held-at-reset-value-0 output, i.e. silence,
    // since this design has no ANC core to supply an alternate source).
    .wr_left(playback_left_q23), .wr_right(playback_right_q23), .wr_valid(audio_rx_frame_tick),
    .rd_clk(audio_clk_tx), .rd_rst_n(audio_active_rst_n_tx), .frame_tick(dac_tx_frame_tick),
    .rd_left(dac_tx_left_q23), .rd_right(dac_tx_right_q23),
    .fifo_overflow(dac_cdc_overflow), .fifo_underflow(dac_cdc_underflow)
  );

  wire i2s_tx_sdata;
  i2s_tx #(.DW(24)) i2s_tx_i (
    .audio_clk(audio_clk_tx), .audio_rst_n(audio_active_rst_n_tx),
    .lrclk(lrclk_tx), .bclk_fall_en(bclk_fall_en_tx), .bit_pos(bit_pos_tx),
    .dac_left_q23(dac_tx_left_q23), .dac_right_q23(dac_tx_right_q23),
    .sdata(i2s_tx_sdata)
  );

  assign i2s_dac_mclk  = mclk_tx;
  assign i2s_dac_lrclk = lrclk_tx;
  assign i2s_dac_bclk  = bclk_tx;
  assign i2s_dac_sdata = i2s_tx_sdata;
  assign i2s_adc_mclk  = mclk;
  assign i2s_adc_lrclk = lrclk;
  assign i2s_adc_bclk  = bclk;

  //-------------------------------------------------------------------------
  // Status: packed into gpio_status_in (read via axi_gpio's GPIO2_DATA).
  // No MODE/FxLMS-core selection needed -- this design has exactly one
  // playback path and one record path.
  //-------------------------------------------------------------------------
  logic audio_clk_locked_sync1, audio_clk_locked_sync2;
  always_ff @(posedge pl_clk or negedge dma_resetn) begin
    if (!dma_resetn) begin
      audio_clk_locked_sync1 <= 1'b0; audio_clk_locked_sync2 <= 1'b0;
    end else begin
      audio_clk_locked_sync1 <= audio_mmcm_locked; audio_clk_locked_sync2 <= audio_clk_locked_sync1;
    end
  end

  logic playback_underflow_p1, playback_underflow_p2;
  logic record_underflow_p1, record_underflow_p2;
  always_ff @(posedge pl_clk or negedge dma_resetn) begin
    if (!dma_resetn) begin
      playback_underflow_p1 <= 1'b0; playback_underflow_p2 <= 1'b0;
      record_underflow_p1 <= 1'b0; record_underflow_p2 <= 1'b0;
    end else begin
      playback_underflow_p1 <= playback_fifo_underflow; playback_underflow_p2 <= playback_underflow_p1;
      record_underflow_p1 <= record_fifo_underflow; record_underflow_p2 <= record_underflow_p1;
    end
  end

  // axi_gpio has no sticky/clear-on-write latch of its own, so the fault
  // bits below are live levels, not the old ctrl_regs' sticky-until-cleared
  // semantics -- a transient overflow/underflow can deassert again before
  // software polls it. Acceptable here since the tool's main use is a
  // pass/fail check right after a play/record run, not a long-run monitor.
  assign gpio_status_in = {
    3'b000,
    record_underflow_p2, record_fifo_overflow,
    playback_underflow_p2, playback_fifo_overflow,
    audio_clk_locked_sync2
  };
endmodule
