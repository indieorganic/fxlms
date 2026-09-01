`timescale 1ns/1ps
// Phase-4 digital closed-loop wrapper. One input AXI-stream beat carries
// x in [23:0] and d (primary disturbance) in [47:24]; output carries y in
// [23:0] and e (the digital-plant-computed residual) in [47:24] -- same
// output layout as fxlms_replay_stream, so capture software needs no
// change. Unlike fxlms_replay_stream, e[n] is not taken from the input
// frame: it is computed on-chip by secondary_path_fir from the core's own
// y[n], closing the loop for real instead of replaying a precomputed e[n].
//
// Most of the sequencing complexity lives in the core (ANC_ERR_WAIT) and
// the FIR (its own multi-cycle dot-product FSM), not here: err_in/err_valid
// are wired straight from the FIR's e_out/e_valid_out to the core, and
// y_in/y_valid_in are wired straight from the core's y_out/y_valid to the
// FIR -- no extra latching needed in either direction, since both sides
// hold their registered outputs stable until the next sample overwrites
// them, and neither side is asked to accept a new input before the
// previous one has been fully consumed.
module fxlms_closed_loop_stream #(
  parameter int DW = 24,
  parameter int PATH_LEN = 750,
  parameter int CTRL_LEN = 1050,
  parameter int S_LEN = 750
) (
  input logic clk, input logic rst_n, input logic enable,
  input logic [63:0] s_tdata, input logic [7:0] s_tkeep,
  input logic s_tlast, input logic s_tvalid, output logic s_tready,
  output logic [63:0] m_tdata, output logic [7:0] m_tkeep,
  output logic m_tlast, output logic m_tvalid, input logic m_tready,
  output logic busy, output logic sample_valid,

  // FxLMS core coefficient load (shat).
  input logic coef_load,
  input logic [$clog2(PATH_LEN)-1:0] coef_load_addr,
  input logic signed [DW-1:0] coef_load_data,

  // Digital-plant (secondary-path model) coefficient load (s_test).
  input logic dplant_coef_load,
  input logic [$clog2(S_LEN)-1:0] dplant_coef_load_addr,
  input logic signed [DW-1:0] dplant_coef_load_data
);
  logic start_anc, sample_tick;
  logic signed [DW-1:0] x_in, d_reg, y_out, err_in;
  logic y_valid, err_valid;
  logic pending;
  logic [7:0] keep_q;
  logic last_q;
  logic valid_q;
  logic anc_started;
  logic core_idle;

  // A sample is not ready to emit until e[n] is valid (err_valid, from the
  // digital plant) -- not just y_valid -- since the output frame carries
  // both y[n] and e[n] together.
  assign s_tready = !enable ? m_tready : (!pending && !valid_q && !start_anc && core_idle);
  assign m_tdata = enable ? {{(64-2*DW){1'b0}}, err_in, y_out} : s_tdata;
  assign m_tkeep = enable ? keep_q : s_tkeep;
  assign m_tlast = enable ? last_q : s_tlast;
  assign m_tvalid = enable ? valid_q : s_tvalid;
  assign busy = pending;

  anc_fxlms_24k_bram #(.DW(DW), .PATH_LEN(PATH_LEN), .CTRL_LEN(CTRL_LEN)) core (
    .clk(clk), .rst_n(rst_n), .sample_tick(sample_tick), .start_id(1'b0),
    .start_anc(start_anc), .load_shat(coef_load), .shat_load_addr(coef_load_addr),
    .shat_load_data(coef_load_data), .id_done(), .anc_active(), .idle(core_idle),
    .probe_in('0), .mic_in('0), .x_in(x_in), .err_in(err_in), .err_valid(err_valid),
    .y_out(y_out), .y_valid(y_valid)
  );

  secondary_path_fir #(.DW(DW), .S_LEN(S_LEN)) dplant (
    .clk(clk), .rst_n(rst_n),
    .coef_load(dplant_coef_load), .coef_load_addr(dplant_coef_load_addr),
    .coef_load_data(dplant_coef_load_data),
    .y_in(y_out), .y_valid_in(y_valid), .d_in(d_reg),
    .e_out(err_in), .e_valid_out(err_valid)
  );

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      start_anc <= 1'b0; sample_tick <= 1'b0; pending <= 1'b0;
      valid_q <= 1'b0; keep_q <= '0; last_q <= 1'b0;
      sample_valid <= 1'b0; anc_started <= 1'b0;
    end else begin
      sample_tick <= 1'b0; sample_valid <= 1'b0;
      if (enable && !anc_started && !pending && !valid_q) begin
        start_anc <= 1'b1;
        anc_started <= 1'b1;
      end else if (start_anc)
        start_anc <= 1'b0;
      if (enable && s_tvalid && s_tready) begin
        x_in  <= $signed(s_tdata[DW-1:0]);
        d_reg <= $signed(s_tdata[2*DW-1:DW]);
        keep_q <= s_tkeep; last_q <= s_tlast;
        sample_tick <= 1'b1; pending <= 1'b1; sample_valid <= 1'b1;
      end
      if (pending && err_valid) begin
        pending <= 1'b0; valid_q <= 1'b1;
      end
      if (valid_q && m_tready) valid_q <= 1'b0;
    end
  end
endmodule
