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
//
// Phase 5: this wrapper no longer owns a private anc_fxlms_24k_bram instance
// -- the core is shared across all three coexisting modes by
// fxlms_core_arbiter.sv (see its header comment for why that's safe). The
// FIR (secondary_path_fir) stays local to this wrapper -- only the ANC core
// itself is shared, since the digital-plant model is specific to Phase 4.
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

  // Digital-plant (secondary-path model) coefficient load (s_test) --
  // local to this wrapper's own FIR, not shared-core state.
  input logic dplant_coef_load,
  input logic [$clog2(S_LEN)-1:0] dplant_coef_load_addr,
  input logic signed [DW-1:0] dplant_coef_load_data,

  // Shared-core request side (to fxlms_core_arbiter.sv).
  output logic core_sample_tick,
  output logic core_start_anc,
  output logic signed [DW-1:0] core_x_in,
  output logic signed [DW-1:0] core_err_in,
  output logic core_err_valid,
  // Shared-core response side (broadcast from fxlms_core_arbiter.sv).
  input logic core_idle,
  input logic signed [DW-1:0] core_y_out,
  input logic core_y_valid
);
  logic signed [DW-1:0] d_reg;
  logic pending;
  logic [7:0] keep_q;
  logic last_q;
  logic valid_q;
  logic anc_started;

  // A sample is not ready to emit until e[n] is valid (core_err_valid, from
  // the digital plant) -- not just core_y_valid -- since the output frame
  // carries both y[n] and e[n] together.
  assign s_tready = !enable ? m_tready : (!pending && !valid_q && !core_start_anc && core_idle);
  assign m_tdata = enable ? {{(64-2*DW){1'b0}}, core_err_in, core_y_out} : s_tdata;
  assign m_tkeep = enable ? keep_q : s_tkeep;
  assign m_tlast = enable ? last_q : s_tlast;
  assign m_tvalid = enable ? valid_q : s_tvalid;
  assign busy = pending;

  secondary_path_fir #(.DW(DW), .S_LEN(S_LEN)) dplant (
    .clk(clk), .rst_n(rst_n),
    .coef_load(dplant_coef_load), .coef_load_addr(dplant_coef_load_addr),
    .coef_load_data(dplant_coef_load_data),
    .y_in(core_y_out), .y_valid_in(core_y_valid), .d_in(d_reg),
    .e_out(core_err_in), .e_valid_out(core_err_valid)
  );

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      core_start_anc <= 1'b0; core_sample_tick <= 1'b0; pending <= 1'b0;
      valid_q <= 1'b0; keep_q <= '0; last_q <= 1'b0;
      sample_valid <= 1'b0; anc_started <= 1'b0;
    end else begin
      core_sample_tick <= 1'b0; sample_valid <= 1'b0;
      if (enable && !anc_started && !pending && !valid_q) begin
        core_start_anc <= 1'b1;
        anc_started <= 1'b1;
      end else if (core_start_anc)
        core_start_anc <= 1'b0;
      if (enable && s_tvalid && s_tready) begin
        core_x_in <= $signed(s_tdata[DW-1:0]);
        d_reg <= $signed(s_tdata[2*DW-1:DW]);
        keep_q <= s_tkeep; last_q <= s_tlast;
        core_sample_tick <= 1'b1; pending <= 1'b1; sample_valid <= 1'b1;
      end
      if (pending && core_err_valid) begin
        pending <= 1'b0; valid_q <= 1'b1;
      end
      if (valid_q && m_tready) valid_q <= 1'b0;
    end
  end
endmodule
