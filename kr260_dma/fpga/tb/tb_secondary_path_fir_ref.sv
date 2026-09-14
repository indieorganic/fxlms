`timescale 1ns/1ps
// Full-scale, open-loop check of secondary_path_fir.sv against the real
// MATLAB reference vectors: drives it with the reference y[n] (not a
// live ANC core's own output) and s_test coefficients, checking e[n]
// against the reference e[n] for exact integer equality across all
// 48000 samples. This isolates secondary_path_fir.sv's own correctness
// from the closed-loop core interaction (see tb_secondary_path_fir.sv
// for the earlier, smaller hand-derived checks).
module tb_secondary_path_fir_ref;
  localparam int DW = 24, S_LEN = 750;
  localparam int AW = $clog2(S_LEN);
  localparam int NSAMP = 48000;

  logic clk = 0, rst_n = 0;
  always #5 clk = ~clk;

  logic coef_load;
  logic [AW-1:0] coef_load_addr;
  logic signed [DW-1:0] coef_load_data;
  logic signed [DW-1:0] y_in, d_in;
  logic y_valid_in;
  logic signed [DW-1:0] e_out;
  logic e_valid_out;

  secondary_path_fir #(.DW(DW), .S_LEN(S_LEN)) dut (
    .clk(clk), .rst_n(rst_n),
    .coef_load(coef_load), .coef_load_addr(coef_load_addr), .coef_load_data(coef_load_data),
    .y_in(y_in), .y_valid_in(y_valid_in), .d_in(d_in),
    .e_out(e_out), .e_valid_out(e_valid_out)
  );

  int s_test [0:S_LEN-1];
  int y_ref  [0:NSAMP-1];
  int d_ref  [0:NSAMP-1];
  int e_ref  [0:NSAMP-1];

  int fd, code, val;
  initial begin
    fd = $fopen("/data/fxlms/matlab/matlab_out_bittrue_fixed_v2_24k/s_true_q23_int.txt", "r");
    for (int i = 0; i < S_LEN; i++) begin code = $fscanf(fd, "%d\n", val); s_test[i] = val; end
    $fclose(fd);
    fd = $fopen("/data/fxlms/matlab/matlab_out_bittrue_fixed_v2_24k/y_q23_int.txt", "r");
    for (int i = 0; i < NSAMP; i++) begin code = $fscanf(fd, "%d\n", val); y_ref[i] = val; end
    $fclose(fd);
    fd = $fopen("/data/fxlms/matlab/matlab_out_bittrue_fixed_v2_24k/d_q23_int.txt", "r");
    for (int i = 0; i < NSAMP; i++) begin code = $fscanf(fd, "%d\n", val); d_ref[i] = val; end
    $fclose(fd);
    fd = $fopen("/data/fxlms/matlab/matlab_out_bittrue_fixed_v2_24k/e_q23_int.txt", "r");
    for (int i = 0; i < NSAMP; i++) begin code = $fscanf(fd, "%d\n", val); e_ref[i] = val; end
    $fclose(fd);

    coef_load = 0; coef_load_addr = 0; coef_load_data = 0;
    y_in = 0; d_in = 0; y_valid_in = 0;
    repeat (4) @(posedge clk);
    rst_n = 1'b1;
    repeat (S_LEN + 10) @(posedge clk);

    for (int i = 0; i < S_LEN; i++) begin
      coef_load = 1'b1; coef_load_addr = i[AW-1:0]; coef_load_data = s_test[i];
      @(posedge clk);
    end
    coef_load = 1'b0;
    @(posedge clk);

    begin
      int mismatches = 0;
      int first_mismatch = -1;
      for (int i = 0; i < NSAMP; i++) begin
        y_in = y_ref[i]; d_in = d_ref[i]; y_valid_in = 1'b1;
        @(posedge clk);
        y_valid_in = 1'b0;
        wait (e_valid_out);
        if (e_out !== e_ref[i][23:0]) begin
          mismatches++;
          if (first_mismatch < 0) first_mismatch = i;
          if (mismatches <= 10) $display("E MISMATCH i=%0d got=%0d expect=%0d", i, $signed(e_out), e_ref[i]);
        end
        @(posedge clk);
      end
      $display("total=%0d mismatches=%0d first_mismatch=%0d", NSAMP, mismatches, first_mismatch);
      if (mismatches == 0) $display("SECONDARY_PATH_FIR_REF_PASS");
      else $display("SECONDARY_PATH_FIR_REF_FAIL");
    end
    $finish;
  end
endmodule
