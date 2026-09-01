`timescale 1ns/1ps
// Phase-III deterministic replay wrapper.  One input AXI-stream beat carries
// x in [23:0] and e in [47:24]; output carries y in [23:0] and the original e
// in [47:24].
//
// Phase 5: this wrapper no longer owns a private anc_fxlms_24k_bram instance
// -- the core is shared across all three coexisting modes by
// fxlms_core_arbiter.sv (see its header comment for why that's safe), and
// this module only produces/consumes the core-facing request/response
// signals as ports. `core_idle`/`core_y_out`/`core_y_valid` are broadcast
// from the arbiter to all three wrappers unconditionally; this wrapper's own
// `enable`-gated sequencing already only reacts to them while it itself is
// the one with a live sample_tick/pending in flight (see fxlms_core_arbiter.sv).
module fxlms_replay_stream #(
  parameter int DW = 24,
  parameter int PATH_LEN = 750,
  parameter int CTRL_LEN = 1050
) (
  input logic clk, input logic rst_n, input logic enable,
  input logic [63:0] s_tdata, input logic [7:0] s_tkeep,
  input logic s_tlast, input logic s_tvalid, output logic s_tready,
  output logic [63:0] m_tdata, output logic [7:0] m_tkeep,
  output logic m_tlast, output logic m_tvalid, input logic m_tready,
  output logic busy, output logic sample_valid,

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
  logic pending;
  logic [63:0] e_frame;
  logic [7:0] keep_q;
  logic last_q;
  logic valid_q;
  logic anc_started;

  // Disabled mode is a transparent Phase-II loopback, preserving the
  // existing DMA smoke test while software prepares replay vectors.
  //
  // A new sample_tick must wait for core_idle, not just for the previous
  // pending/valid_q bookkeeping to clear: y_valid pulses once y_out is ready,
  // well before the core finishes its coefficient-update phase and actually
  // returns to IDLE. Accepting a new sample (and asserting sample_tick)
  // before that leaves the core still busy, so the tick is silently dropped
  // and the core stalls forever waiting for one that never arrives.
  assign s_tready = !enable ? m_tready : (!pending && !valid_q && !core_start_anc && core_idle);
  assign m_tdata = enable ? {{(64-2*DW){1'b0}}, e_frame[2*DW-1:DW], core_y_out} : s_tdata;
  assign m_tkeep = enable ? keep_q : s_tkeep;
  assign m_tlast = enable ? last_q : s_tlast;
  assign m_tvalid = enable ? valid_q : s_tvalid;

  // core_err_in is already latched and held stable by this wrapper (see
  // always_ff below) long before ANC_DOT even starts, so it is valid the
  // instant the core wants it -- tie core_err_valid high permanently for
  // the original, zero-extra-cycle Phase 3 timing.
  assign core_err_valid = 1'b1;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      core_start_anc <= 1'b0; core_sample_tick <= 1'b0; pending <= 1'b0;
      valid_q <= 1'b0; e_frame <= '0; keep_q <= '0; last_q <= 1'b0;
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
        core_err_in <= $signed(s_tdata[2*DW-1:DW]);
        e_frame <= s_tdata;
        keep_q <= s_tkeep; last_q <= s_tlast;
        core_sample_tick <= 1'b1; pending <= 1'b1; sample_valid <= 1'b1;
      end
      if (pending && core_y_valid) begin
        pending <= 1'b0; valid_q <= 1'b1;
      end
      if (valid_q && m_tready) valid_q <= 1'b0;
    end
  end
endmodule
