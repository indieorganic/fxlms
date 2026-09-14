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
// backpressure to the live audio path: it is a single-entry
// register: new samples are dropped and counted while a prior beat stalls, per the plan's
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

  // Optional recording tap (pl_clk domain). In the default mode it carries
  // y[n] in [23:0] and the error-mic sample in [47:24]. record_source_raw
  // selects raw I2S RX left/right instead for WAV capture.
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
  input logic id_enable,
  input logic record_source_raw,
  input logic core_id_done,
  output logic core_start_id,
  output logic signed [DW-1:0] core_probe_in, core_mic_in,
  output logic [31:0] id_completed,
  input  logic core_idle,
  input  logic signed [DW-1:0] core_y_out,
  input  logic core_y_valid
);
  // ID is an explicit session, selected while disabled/idle. Probe commands
  // use the same output FIFO/stage/frame boundary as ANC commands.
  logic pending, read_pending, started, session_id;
  logic [31:0] prng;
  logic signed [DW-1:0] err_latched, ref_latched, command;
  logic command_valid;
  logic [2*DW-1:0] adc_data;
  logic adc_valid, adc_empty, adc_full, adc_overflow_a;
  logic dac_empty, dac_full, dac_valid;
  logic enable_a1, enable_a2;
  logic adc_overflow_p1, adc_overflow_p2;
  wire pop_adc = !pending && !read_pending && !adc_empty &&
                 (!enable || (started && core_idle && !core_start_anc && !core_start_id));
  function automatic [31:0] next_random(input [31:0] state);
    reg [31:0] t;
    begin t=state^(state<<13); t=t^(t>>17); next_random=t^(t<<5); end
  endfunction
  always_ff @(posedge audio_clk or negedge audio_rst_n) begin
    if (!audio_rst_n) begin enable_a1<=0; enable_a2<=0; end
    else begin enable_a1<=enable; enable_a2<=enable_a1; end
  end
  audio_cdc_fifo #(.WIDTH(2*DW),.DEPTH_LOG2(2)) adc_cdc (
    .wr_clk(audio_clk),.wr_rst_n(audio_rst_n),.wr_data({adc_left_q23,adc_right_q23}),
    .wr_en(adc_frame_valid && enable_a2),.wr_full(adc_full),.wr_overflow(adc_overflow_a),
    .rd_clk(clk),.rd_rst_n(rst_n),.rd_data(adc_data),.rd_valid(adc_valid),
    .rd_en(pop_adc),.rd_empty(adc_empty),.rd_underflow(adc_fifo_underflow));
  always_ff @(posedge clk or negedge rst_n) begin
    if(!rst_n) begin adc_overflow_p1<=0; adc_overflow_p2<=0; end
    else begin adc_overflow_p1<=adc_overflow_a; adc_overflow_p2<=adc_overflow_p1; end
  end
  assign adc_fifo_overflow=adc_overflow_p2;
  audio_cdc_fifo #(.WIDTH(DW),.DEPTH_LOG2(2)) dac_cdc (
    .wr_clk(clk),.wr_rst_n(rst_n),.wr_data(command),.wr_en(command_valid),
    .wr_full(dac_full),.wr_overflow(dac_fifo_overflow),
    .rd_clk(audio_clk),.rd_rst_n(audio_rst_n),.rd_data(y_out_audio),.rd_valid(dac_valid),
    .rd_en(!dac_empty),.rd_empty(dac_empty),.rd_underflow());
  assign y_out_audio_valid=dac_valid;
  // Empty polling is legal. Deadline monitoring is separate from FIFO pops.
  assign dac_fifo_underflow=1'b0;
  assign core_err_valid=1'b1;
  assign busy=pending || read_pending || !core_idle;
  always_ff @(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
      pending<=0; read_pending<=0; started<=0; session_id<=0;
      core_sample_tick<=0; core_start_anc<=0; core_start_id<=0;
      core_x_in<=0; core_err_in<=0; core_probe_in<=0; core_mic_in<=0;
      command<=0; command_valid<=0; err_latched<=0; ref_latched<=0; sample_valid<=0;
      prng<=32'd7; id_completed<=0;
    end else begin
      core_sample_tick<=0; core_start_anc<=0; core_start_id<=0;
      command_valid<=0; sample_valid<=0;
      if(!enable && !busy) started<=0;
      if(enable && !started && core_idle) begin
        started<=1; session_id<=id_enable;
        if(id_enable) begin core_start_id<=1; prng<=32'd7; id_completed<=0; end
        else core_start_anc<=1;
      end
      if(pop_adc) read_pending<=1;
      if(adc_valid) read_pending<=0;
      if(adc_valid && enable) begin
        pending<=1; core_sample_tick<=1; sample_valid<=1;
        core_x_in<=adc_data[2*DW-1:DW]; core_err_in<=adc_data[DW-1:0];
        core_mic_in<=adc_data[DW-1:0]; err_latched<=adc_data[DW-1:0];
        ref_latched<=adc_data[2*DW-1:DW];
        if(session_id) begin
          core_probe_in<=$signed(prng[31:8]) >>> 3;
          command<=$signed(prng[31:8]) >>> 3; command_valid<=1;
          prng<=next_random(prng);
        end
      end
      if(pending && !session_id && core_y_valid) begin
        command<=core_y_out; command_valid<=1;
      end
      if(pending && session_id && core_id_done) begin
        pending<=0; id_completed<=id_completed+1;
      end else if(pending && !session_id && core_idle && !core_sample_tick) pending<=0;
    end
  end

  // Keep an offered AXI beat stable under backpressure; drop new results.
  // One stereo sample per packet allows arbitrary short/final captures.
  logic [63:0] rec_reg;
  logic rec_valid_reg;
  wire result_valid=pending && (session_id ? core_id_done : core_y_valid);
  always_ff @(posedge clk or negedge rst_n) begin
    if(!rst_n) begin rec_reg<=0; rec_valid_reg<=0; capture_drop_count<=0; end
    else begin
      if(rec_valid_reg && m_tready) rec_valid_reg<=0;
      if(result_valid) begin
        if(rec_valid_reg && !m_tready) capture_drop_count<=capture_drop_count+1;
        else begin
          rec_reg <= record_source_raw ? {{(64-2*DW){1'b0}},err_latched,ref_latched} :
                     {{(64-2*DW){1'b0}},err_latched,(session_id ? core_probe_in : core_y_out)};
          rec_valid_reg<=1;
        end
      end
    end
  end
  assign m_tdata=rec_reg; assign m_tvalid=rec_valid_reg;
  assign m_tkeep=8'hff; assign m_tlast=1'b1;
endmodule
