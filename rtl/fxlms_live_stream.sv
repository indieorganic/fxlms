`timescale 1ns/1ps
// Phase 5: live I2S closed-loop wrapper. Unlike fxlms_replay_stream.sv/
// fxlms_closed_loop_stream.sv, this wrapper is not DMA-paced -- it is
// paced by the audio_clk domain's LRCLK cadence (via i2s_rx's
// adc_frame_valid), crossing into/out of the pl_clk domain (where the
// shared FxLMS core lives, via fxlms_core_arbiter.sv) through two
// audio_cdc_fifo instances. See docs/phase5_i2s_codec_plan.md, "Stream
// router changes."
//
// adc_left_q23 (the reference microphone) drives core_x_in; adc_right_q23
// (the error microphone) drives core_err_in, with core_err_valid tied
// high -- a live microphone reading is available synchronously with the
// ADC frame, unlike Phase 4's digital-plant FIR, so this is architecturally
// closer to Phase 3's core usage than Phase 4's (see anc_fxlms_24k_bram.sv's
// err_valid port comment).
//
// The optional recording tap (m_tdata/m_tvalid/m_tready) must never apply
// backpressure to the live audio path: it is a single-entry "latest
// sample" register, not a blocking queue -- an undrained previous sample
// is simply overwritten and counted in capture_drop_count, per the plan's
// "recording must never apply backpressure to the live audio path."
module fxlms_live_stream #(
  parameter int DW = 24,
  parameter int PATH_LEN = 750,
  parameter int CTRL_LEN = 1050
) (
  input  logic clk, input logic rst_n, input logic enable,        // pl_clk domain
  input  logic audio_clk, input logic audio_rst_n,                 // audio_clk domain

  // From i2s_rx (audio_clk domain).
  input  logic signed [DW-1:0] adc_left_q23,
  input  logic signed [DW-1:0] adc_right_q23,
  input  logic adc_frame_valid,

  // To audio_output_stage (audio_clk domain).
  output logic signed [DW-1:0] y_out_audio,
  output logic y_out_audio_valid,

  // Optional recording tap (pl_clk domain), same output frame layout as
  // fxlms_replay_stream/fxlms_closed_loop_stream: y[n] in [23:0], e[n]
  // (here, the error-mic sample used for this ANC update) in [47:24].
  output logic [63:0] m_tdata,
  output logic [7:0] m_tkeep,
  output logic m_tlast,
  output logic m_tvalid,
  input  logic m_tready,
  output logic [31:0] capture_drop_count,

  output logic busy,
  output logic sample_valid,

  // FIFO fault pulses, all already in the pl_clk domain by the time they
  // reach this port (see the comment above their generation below) --
  // axi_control_regs.sv is expected to latch these sticky.
  output logic adc_fifo_overflow,
  output logic adc_fifo_underflow,
  output logic dac_fifo_overflow,
  output logic dac_fifo_underflow,

  // Shared-core request side (to fxlms_core_arbiter.sv), pl_clk domain.
  output logic core_sample_tick,
  output logic core_start_anc,
  output logic signed [DW-1:0] core_x_in,
  output logic signed [DW-1:0] core_err_in,
  output logic core_err_valid,
  // Shared-core response side (broadcast from fxlms_core_arbiter.sv).
  input  logic core_idle,
  input  logic signed [DW-1:0] core_y_out,
  input  logic core_y_valid
);
  // pl_clk-domain core request sequencing state, declared up front since
  // the CDC FIFO instantiations below reference it in their port
  // connections.
  logic pending;
  logic anc_started;
  logic signed [DW-1:0] err_latched;
  logic adc_cdc_rd_en;

  // ADC frame (audio_clk) -> pl_clk.
  logic adc_cdc_wr_full;
  logic [2*DW-1:0] adc_cdc_rd_data;
  logic adc_cdc_rd_valid, adc_cdc_rd_empty;

  logic adc_cdc_wr_overflow_audio, adc_cdc_wr_overflow_sync1, adc_cdc_wr_overflow_sync2;

  audio_cdc_fifo #(.WIDTH(2*DW), .DEPTH_LOG2(2)) adc_cdc (
    .wr_clk(audio_clk), .wr_rst_n(audio_rst_n),
    .wr_data({adc_left_q23, adc_right_q23}), .wr_en(adc_frame_valid), .wr_full(adc_cdc_wr_full),
    .wr_overflow(adc_cdc_wr_overflow_audio),
    .rd_clk(clk), .rd_rst_n(rst_n),
    .rd_data(adc_cdc_rd_data), .rd_valid(adc_cdc_rd_valid),
    .rd_en(adc_cdc_rd_en), .rd_empty(adc_cdc_rd_empty), .rd_underflow(adc_fifo_underflow)
  );
  // adc_cdc's wr_overflow pulses in the audio_clk domain; pl_clk is
  // faster, so a plain 2-flop synchronizer reliably catches it (the
  // unsafe CDC direction is a narrow pulse crossing INTO a slower or
  // comparable-rate domain, not this one). rd_underflow above is already
  // native to the pl_clk domain (adc_cdc's rd_clk is clk), no sync needed.
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      adc_cdc_wr_overflow_sync1 <= 1'b0;
      adc_cdc_wr_overflow_sync2 <= 1'b0;
    end else begin
      adc_cdc_wr_overflow_sync1 <= adc_cdc_wr_overflow_audio;
      adc_cdc_wr_overflow_sync2 <= adc_cdc_wr_overflow_sync1;
    end
  end
  assign adc_fifo_overflow = adc_cdc_wr_overflow_sync2;
  // adc_frame_valid pulses once per LRCLK period (~1024 audio_clk cycles),
  // far below this small FIFO's throughput -- wr_full is not expected to
  // assert in normal operation; if it does (the pl_clk side has stalled
  // for a full frame), the dropped frame is the same "audio isn't
  // real-time anymore" condition the deadline/timeout monitoring this
  // wrapper does not itself implement is meant to catch upstream.
  assign adc_cdc_rd_en = enable && !pending && core_idle && !core_start_anc;

  // y[n] (pl_clk) -> audio_clk.
  logic dac_cdc_wr_full;
  logic dac_cdc_rd_valid, dac_cdc_rd_empty;

  logic dac_cdc_rd_underflow_audio, dac_cdc_rd_underflow_sync1, dac_cdc_rd_underflow_sync2;

  audio_cdc_fifo #(.WIDTH(DW), .DEPTH_LOG2(2)) dac_cdc (
    .wr_clk(clk), .wr_rst_n(rst_n),
    .wr_data(core_y_out), .wr_en(pending && core_y_valid), .wr_full(dac_cdc_wr_full),
    .wr_overflow(dac_fifo_overflow),
    .rd_clk(audio_clk), .rd_rst_n(audio_rst_n),
    .rd_data(y_out_audio), .rd_valid(dac_cdc_rd_valid),
    .rd_en(1'b1), .rd_empty(dac_cdc_rd_empty), .rd_underflow(dac_cdc_rd_underflow_audio)
  );
  assign y_out_audio_valid = dac_cdc_rd_valid;
  // dac_cdc.wr_overflow is already native to pl_clk (dac_cdc's wr_clk is
  // clk); rd_underflow pulses in the audio_clk domain and needs the same
  // safe-direction 2-flop sync as adc_cdc's wr_overflow above.
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      dac_cdc_rd_underflow_sync1 <= 1'b0;
      dac_cdc_rd_underflow_sync2 <= 1'b0;
    end else begin
      dac_cdc_rd_underflow_sync1 <= dac_cdc_rd_underflow_audio;
      dac_cdc_rd_underflow_sync2 <= dac_cdc_rd_underflow_sync1;
    end
  end
  assign dac_fifo_underflow = dac_cdc_rd_underflow_sync2;

  assign core_err_valid = 1'b1;
  assign busy = pending;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      core_start_anc <= 1'b0;
      core_sample_tick <= 1'b0;
      pending <= 1'b0;
      anc_started <= 1'b0;
      sample_valid <= 1'b0;
      err_latched <= '0;
    end else begin
      core_sample_tick <= 1'b0;
      sample_valid <= 1'b0;

      if (enable && !anc_started && !pending) begin
        core_start_anc <= 1'b1;
        anc_started <= 1'b1;
      end else if (core_start_anc) begin
        core_start_anc <= 1'b0;
      end

      if (adc_cdc_rd_valid) begin
        core_x_in   <= adc_cdc_rd_data[2*DW-1:DW];
        core_err_in <= adc_cdc_rd_data[DW-1:0];
        err_latched <= adc_cdc_rd_data[DW-1:0];
        core_sample_tick <= 1'b1;
        pending <= 1'b1;
        sample_valid <= 1'b1;
      end

      if (pending && core_y_valid) begin
        pending <= 1'b0;
      end
    end
  end

  // Recording tap: single-entry, drop-on-overflow.
  logic [63:0] rec_reg;
  logic rec_valid_reg;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rec_reg <= '0;
      rec_valid_reg <= 1'b0;
      capture_drop_count <= '0;
    end else begin
      if (pending && core_y_valid) begin
        if (rec_valid_reg && !m_tready) capture_drop_count <= capture_drop_count + 1'b1;
        rec_reg <= {{(64-2*DW){1'b0}}, err_latched, core_y_out};
        rec_valid_reg <= 1'b1;
      end else if (rec_valid_reg && m_tready) begin
        rec_valid_reg <= 1'b0;
      end
    end
  end

  assign m_tdata = rec_reg;
  assign m_tvalid = rec_valid_reg;
  assign m_tkeep = 8'hff;
  assign m_tlast = 1'b0;
endmodule
