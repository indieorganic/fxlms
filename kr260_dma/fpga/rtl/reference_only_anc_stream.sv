`timescale 1ns/1ps
// Sample-domain integration boundary: reference drives the controller, error
// is copied to an analysis stream only. No error-derived validity/guard input.
// This is not an I2S/AXI integration and does not replace existing board modes.
module reference_only_anc_stream #(
  parameter int TAPS=256,
  parameter int AW=(TAPS<2)?1:$clog2(TAPS)
) (
  input logic clk,rst_n,
  input logic load_begin,coef_we,
  input logic [AW-1:0] coef_addr,
  input logic signed [23:0] coef_data,
  input logic [5:0] cfg_fraction,
  input logic [16:0] cfg_ramp_step,
  input logic [23:0] cfg_limit,cfg_guard,
  input logic sample_valid,
  output logic sample_ready,
  input logic signed [23:0] reference_in,error_analysis_in,
  input logic transport_fault,stop,
  output logic signed [23:0] command_out,
  output logic command_valid,limited,loaded,busy,
  output logic [4:0] faults,
  output logic signed [23:0] analysis_reference,analysis_error,
  output logic analysis_valid
);
  reference_only_fir_core #(.TAPS(TAPS),.AW(AW)) core (
    .clk,.rst_n,.load_begin,.coef_we,.coef_addr,.coef_data,
    .coef_read_addr({AW{1'b0}}),.coef_read_data(),
    .cfg_fraction,.cfg_ramp_step,.cfg_limit,.cfg_guard,
    .sample_valid,.sample_ready,.reference_in,.transport_fault,.stop,
    .command_out,.command_valid,.limited,.loaded,.busy,.faults
  );
  always_ff @(posedge clk) begin
    if (!rst_n) begin analysis_valid<=0;analysis_reference<=0;analysis_error<=0;end
    else begin
      analysis_valid<=sample_valid && sample_ready;
      if (sample_valid && sample_ready) begin
        analysis_reference<=reference_in;analysis_error<=error_analysis_in;
      end
    end
  end
endmodule
