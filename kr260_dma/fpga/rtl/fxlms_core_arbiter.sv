`timescale 1ns/1ps
// Phase 5: the single anc_fxlms_24k_bram instance shared by all three
// coexisting stream wrappers (Phase 3 replay, Phase 4 digital closed loop,
// Phase 5 live I2S; mode==3, I2S WAV playback, needs no ANC processing and
// is kept explicitly idle below), selected by `mode` -- the "shared core
// via mux"
// architecture from docs/phase5_i2s_codec_plan.md's "Core sharing" section,
// as opposed to giving each wrapper its own core instance the way Phase 3/4
// did.
//
// A mode change stops new requests from the old wrapper, but must not remove
// its operands/err_valid from a transaction already in flight. In particular,
// live-record switches to mode 3 for its trailing raw-ADC baseline while the
// core may still be in ANC_DOT. Switching err_valid to 0 there strands the
// core in ANC_ERR_WAIT and trips the live processing deadline (fault bit 2).
// Retain the accepting wrapper's ownership until the core returns idle.
// Wrappers must hold their transaction operands until idle, as before.
// Response signals remain broadcast; each wrapper qualifies them with its
// own pending transaction.
//
// One consequence of sharing a single core across all three modes: w_ctrl,
// x_hist, and xf_hist now carry real adaptive state across a mode switch,
// not just across reruns of the same mode. Every FxLMS test tool
// (phase3_replay_test.c, phase4_closed_loop_test.c, and phase5_live_test.c)
// already pulses DMA_RESET at startup for exactly this reason (see
// sw/README_phase3_replay.md) -- that same pulse is now also what makes
// switching from one mode to another start from the MATLAB-reference's
// assumed all-zero state, not just what makes rerunning one mode twice
// safe. `start_anc` needs no per-wrapper arbitration beyond the mux below:
// anc_active is sticky core-global state (set once, never cleared by any
// of these three wrappers), so whichever wrapper is currently selected by
// `mode` asserting its own one-shot start_anc request is sufficient --
// the other two never assert theirs while inactive.
module fxlms_core_arbiter #(
  parameter int DW = 24,
  parameter int PATH_LEN = 750,
  parameter int CTRL_LEN = 1050,
  // NLMS (see anc_fxlms_24k_bram). Only the live (p5) path may enable it;
  // Phase3/Phase4 always run the original fixed-mu update.
  parameter bit NLMS_ENABLE = 1'b0
) (
  input logic clk,
  input logic rst_n,
  input logic [1:0] mode,

  // Coefficient load: direct pass-through to the one shared core, not
  // muxed by mode -- only one load sequence ever runs at a time, driven by
  // software, exactly as when two separate cores were both broadcast the
  // same load in Phase 4.
  input logic load_shat,
  input logic [$clog2(PATH_LEN)-1:0] shat_load_addr,
  input logic signed [DW-1:0] shat_load_data,

  // Per-wrapper request side, mode 0/1/2 = Phase 3/4/5. mode 3 (I2S WAV
  // playback) has no request bundle of its own -- it keeps the shared core
  // idle, see the explicit case below.
  input logic p3_sample_tick, p4_sample_tick, p5_sample_tick,
  input logic p3_start_anc,   p4_start_anc,   p5_start_anc,
  input logic signed [DW-1:0] p3_x_in, p4_x_in, p5_x_in,
  input logic signed [DW-1:0] p3_err_in, p4_err_in, p5_err_in,
  input logic p3_err_valid, p4_err_valid, p5_err_valid,

  // Broadcast response side.
  input logic p5_start_id,
  input logic signed [DW-1:0] p5_probe_in, p5_mic_in,
  input logic [$clog2(PATH_LEN)-1:0] shat_read_addr,
  output logic signed [DW-1:0] shat_read_data,
  output logic id_done,
  output logic idle,
  output logic signed [DW-1:0] y_out,
  output logic y_valid,
  input  logic [DW-1:0] p5_nlms_mu_q23,
  output logic [DW-1:0] nlms_gain,
  output logic [63:0] xf_pwr
);

  logic sample_tick, start_anc;
  logic signed [DW-1:0] x_in, err_in;
  logic err_valid;
  logic [1:0] transaction_mode;
  wire [1:0] selected_mode = idle ? mode : transaction_mode;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) transaction_mode <= 2'd3;
    else if (idle) transaction_mode <= mode;
  end

  always_comb begin
    case (selected_mode)
      2'd1: begin
        sample_tick = p4_sample_tick; start_anc = p4_start_anc;
        x_in = p4_x_in; err_in = p4_err_in; err_valid = p4_err_valid;
      end
      2'd2: begin
        sample_tick = p5_sample_tick; start_anc = p5_start_anc;
        x_in = p5_x_in; err_in = p5_err_in; err_valid = p5_err_valid;
      end
      2'd3: begin
        // I2S WAV playback: no ANC request bundle, keep the shared core idle.
        sample_tick = 1'b0; start_anc = 1'b0;
        x_in = '0; err_in = '0; err_valid = 1'b0;
      end
      default: begin
        sample_tick = p3_sample_tick; start_anc = p3_start_anc;
        x_in = p3_x_in; err_in = p3_err_in; err_valid = p3_err_valid;
      end
    endcase
  end

  wire [DW-1:0] nlms_mu = (NLMS_ENABLE && selected_mode == 2'd2) ? p5_nlms_mu_q23 : '0;

  anc_fxlms_24k_bram #(.DW(DW), .PATH_LEN(PATH_LEN), .CTRL_LEN(CTRL_LEN), .NLMS_ENABLE(NLMS_ENABLE)) core (
    .clk(clk), .rst_n(rst_n), .sample_tick(sample_tick), .start_id(selected_mode==2 ? p5_start_id : 1'b0),
    .start_anc(start_anc), .load_shat(load_shat), .shat_load_addr(shat_load_addr),
    .shat_load_data(shat_load_data), .id_done(id_done), .shat_read_addr(shat_read_addr), .shat_read_data(shat_read_data), .anc_active(), .idle(idle),
    .probe_in(p5_probe_in), .mic_in(p5_mic_in), .x_in(x_in), .err_in(err_in), .err_valid(err_valid),
    .y_out(y_out), .y_valid(y_valid),
    .anc_nlms_mu_q23(nlms_mu), .anc_nlms_gain(nlms_gain), .anc_xf_pwr(xf_pwr)
  );
endmodule
