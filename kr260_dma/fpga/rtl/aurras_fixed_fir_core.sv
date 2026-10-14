`timescale 1ns/1ps
// KR260 adaptation of Aurras's delayed, inverted impulse-response convolution.
// Aurras source: https://github.com/matthewcaren/aurras at
// d92ab9c65ff81fd01b80be4e50821253ddd69e09 (MIT).
// Original copyright (c) 2024 Matthew Caren, Bryan Jangeesingh,
// Jonas Rajagopal. KR260 adaptation: see AURRAS_LICENSE.txt.
// This is a fixed feed-forward filter, not an adaptive FxLMS controller.
// The 750 Q1.23 taps are supplied through the existing coefficient port.
module aurras_fixed_fir_core #(
  parameter int DW = 24,
  parameter int TAPS = 750
) (
  input  logic clk, rst_n,
  input  logic start_anc, sample_tick,
  input  logic load_coef,
  input  logic [$clog2(TAPS)-1:0] coef_addr,
  input  logic signed [DW-1:0] coef_data,
  input  logic signed [DW-1:0] x_in,
  input logic [$clog2(TAPS)-1:0] read_addr,
  output logic signed [DW-1:0] read_data,
  output logic idle,
  output logic signed [DW-1:0] y_out,
  output logic y_valid
);
  localparam int AW = $clog2(TAPS);
  localparam int ACCW = 2*DW + AW + 1;
  localparam logic [AW:0] TAPS_COUNT = (AW+1)'(TAPS);
  localparam logic [AW-1:0] LAST = AW'(TAPS-1);
  logic signed [DW-1:0] coef [0:TAPS-1];
  logic signed [DW-1:0] hist [0:TAPS-1];
  logic [AW-1:0] wr_ptr, rd_ptr, tap;
  logic [AW:0] valid_samples;
  logic signed [DW-1:0] coef_q, hist_q;
  logic signed [ACCW-1:0] acc;
  logic [1:0] state;
  localparam logic [1:0] READY=0, READ=1, MAC=2, DONE=3;
  assign idle = (state == READY);

  // Saturate the inverted Q1.23 convolution to the DAC's sample width.
  function automatic logic signed [DW-1:0] sat_neg(input logic signed [ACCW-1:0] value);
    logic signed [ACCW-1:0] scaled;
    begin
      scaled = -(value >>> (DW-1));
      if (scaled > $signed({{(ACCW-DW){1'b0}},1'b0,{(DW-1){1'b1}}}))
        sat_neg = {1'b0,{(DW-1){1'b1}}};
      else if (scaled < $signed({{(ACCW-DW){1'b1}},1'b1,{(DW-1){1'b0}}}))
        sat_neg = {1'b1,{(DW-1){1'b0}}};
      else sat_neg = scaled[DW-1:0];
    end
  endfunction

  always_ff @(posedge clk) if (idle && read_addr<TAPS) read_data <= coef[read_addr];

  always_ff @(posedge clk) begin
    if (load_coef && idle && {1'b0,coef_addr} < TAPS_COUNT) coef[coef_addr] <= coef_data;
    if (!rst_n) begin
      state <= READY; wr_ptr <= 0; rd_ptr <= 0; tap <= 0;
      valid_samples <= 0; acc <= 0; coef_q <= 0; hist_q <= 0;
      y_out <= 0; y_valid <= 0;
    end else begin
      y_valid <= 0;
      if (start_anc && idle) begin
        // A new run starts with empty history; coefficients survive until reset/reload.
        wr_ptr <= 0;
        valid_samples <= 0;
      end
      case (state)
        READY: if (sample_tick) begin
          hist[wr_ptr] <= x_in;
          rd_ptr <= wr_ptr;
          tap <= 0;
          acc <= 0;
          if (valid_samples < TAPS_COUNT) valid_samples <= valid_samples + 1'b1;
          wr_ptr <= (wr_ptr == LAST) ? '0 : wr_ptr + 1'b1;
          state <= READ;
        end
        READ: begin
          // The new sample is read from BRAM after its READY-state write.
          coef_q <= coef[tap];
          hist_q <= hist[rd_ptr];
          state <= MAC;
        end
        MAC: begin
          if ({1'b0,tap} < valid_samples) acc <= acc + coef_q * hist_q;
          if (tap == LAST) state <= DONE;
          else begin
            tap <= tap + 1'b1;
            rd_ptr <= (rd_ptr == 0) ? LAST : rd_ptr - 1'b1;
            state <= READ;
          end
        end
        DONE: begin
          y_out <= sat_neg(acc);
          y_valid <= 1;
          state <= READY;
        end
        default: state <= READY;
      endcase
    end
  end
endmodule
