`timescale 1ns/1ps
// Phase-III deterministic replay wrapper.  One input AXI-stream beat carries
// x in [23:0] and e in [47:24]; output carries y in [23:0] and the original e
// in [47:24].  The core remains standalone RTL and is not part of the BD.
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
  input logic coef_load,
  input logic [$clog2(PATH_LEN)-1:0] coef_load_addr,
  input logic signed [DW-1:0] coef_load_data
);
  logic start_anc, sample_tick;
  logic signed [DW-1:0] x_in, err_in, y_out;
  logic y_valid;
  logic pending;
  logic [63:0] e_frame;
  logic [7:0] keep_q;
  logic last_q;
  logic valid_q;
  logic anc_started;
  logic core_idle;

  // Disabled mode is a transparent Phase-II loopback, preserving the
  // existing DMA smoke test while software prepares replay vectors.
  //
  // A new sample_tick must wait for core_idle, not just for the previous
  // pending/valid_q bookkeeping to clear: y_valid pulses once y_out is ready,
  // well before the core finishes its coefficient-update phase and actually
  // returns to IDLE. Accepting a new sample (and asserting sample_tick)
  // before that leaves the core still busy, so the tick is silently dropped
  // and the core stalls forever waiting for one that never arrives.
  assign s_tready = !enable ? m_tready : (!pending && !valid_q && !start_anc && core_idle);
  assign m_tdata = enable ? {{(64-2*DW){1'b0}}, e_frame[2*DW-1:DW], y_out} : s_tdata;
  assign m_tkeep = enable ? keep_q : s_tkeep;
  assign m_tlast = enable ? last_q : s_tlast;
  assign m_tvalid = enable ? valid_q : s_tvalid;

  anc_fxlms_24k_bram #(.DW(DW), .PATH_LEN(PATH_LEN), .CTRL_LEN(CTRL_LEN)) core (
    .clk(clk), .rst_n(rst_n), .sample_tick(sample_tick), .start_id(1'b0),
    .start_anc(start_anc), .load_shat(coef_load), .shat_load_addr(coef_load_addr),
    .shat_load_data(coef_load_data), .id_done(), .anc_active(), .idle(core_idle),
    .probe_in('0), .mic_in('0), .x_in(x_in), .err_in(err_in),
    // err_in is already latched and held stable by this wrapper (see
    // always_ff below) long before ANC_DOT even starts, so it is valid
    // the instant the core wants it -- tie err_valid high permanently for
    // the original, zero-extra-cycle Phase 3 timing.
    .err_valid(1'b1),
    .y_out(y_out), .y_valid(y_valid)
  );

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      start_anc <= 1'b0; sample_tick <= 1'b0; pending <= 1'b0;
      valid_q <= 1'b0; e_frame <= '0; keep_q <= '0; last_q <= 1'b0;
      sample_valid <= 1'b0; anc_started <= 1'b0;
    end else begin
      sample_tick <= 1'b0; sample_valid <= 1'b0;
      if (enable && !anc_started && !pending && !valid_q) begin
        start_anc <= 1'b1;
        anc_started <= 1'b1;
      end else if (start_anc)
        start_anc <= 1'b0;
      if (enable && s_tvalid && s_tready) begin
        x_in <= $signed(s_tdata[DW-1:0]);
        err_in <= $signed(s_tdata[2*DW-1:DW]);
        e_frame <= s_tdata;
        keep_q <= s_tkeep; last_q <= s_tlast;
        sample_tick <= 1'b1; pending <= 1'b1; sample_valid <= 1'b1;
      end
      if (pending && y_valid) begin
        pending <= 1'b0; valid_q <= 1'b1;
      end
      if (valid_q && m_tready) valid_q <= 1'b0;
    end
  end
endmodule
