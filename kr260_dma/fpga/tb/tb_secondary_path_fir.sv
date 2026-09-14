`timescale 1ns/1ps
// Quick standalone check for the re-timed secondary_path_fir.sv (BRAM
// inference rework, see its own header comment) -- verifies basic
// dot-product math against hand-computed expected values before spending
// a full Vivado build cycle on it.
module tb_secondary_path_fir;
  localparam int DW = 24, S_LEN = 750;
  localparam int AW = $clog2(S_LEN);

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

  int errors = 0;
  task automatic check(string what, logic signed [DW-1:0] got, logic signed [DW-1:0] expect_);
    if (got !== expect_) begin
      $display("FAIL: %s got=%0d expect=%0d", what, got, expect_);
      errors++;
    end
  endtask

  // 24-bit saturating Q1.23 semantics, mirroring the DUT's own sat24().
  function automatic longint sat24(longint x);
    longint maxv = 64'sd8388607, minv = -64'sd8388608;
    if (x > maxv) return maxv;
    if (x < minv) return minv;
    return x;
  endfunction

  task automatic load_coef(int addr, int val);
    coef_load = 1'b1; coef_load_addr = addr[AW-1:0]; coef_load_data = val;
    @(posedge clk);
    coef_load = 1'b0;
  endtask

  task automatic submit(int y, int d, output logic signed [DW-1:0] e);
    y_in = y; d_in = d; y_valid_in = 1'b1;
    @(posedge clk);
    y_valid_in = 1'b0;
    wait (e_valid_out);
    e = e_out;
    @(posedge clk);
  endtask

  initial begin
    coef_load = 0; coef_load_addr = 0; coef_load_data = 0;
    y_in = 0; d_in = 0; y_valid_in = 0;

    repeat (4) @(posedge clk);
    rst_n = 1'b1;

    // Wait for the walking-clear reset (S_LEN cycles) to finish -- same
    // idle-wait discipline used everywhere else in this project.
    repeat (S_LEN + 10) @(posedge clk);

    // ---- All coefficients zero (the CLR reset's own job): ysec must be
    // exactly 0 regardless of addressing, so e == d exactly -- an
    // addressing-independent sanity check that the full S_LEN-tap loop
    // drains correctly end-to-end with the re-timed pipeline. ----
    begin
      logic signed [DW-1:0] e;
      submit(12345, 6789, e);
      check("all-zero coefficients: e == d", e, 24'sd6789);
    end
    begin
      logic signed [DW-1:0] e;
      submit(-500, -42, e);
      check("all-zero coefficients, negative values: e == d", e, -24'sd42);
    end

    // ---- Single nonzero tap at index 0: e[0] = sat(d - sat(coef0*y0)).
    // Tap 0 always addresses the most-recently-written history sample
    // (mod_addr(wr_ptr,0,len) = wr_ptr-1, the slot just written), so this
    // is addressing-order-independent regardless of prior submits. ----
    load_coef(0, 32'sh40_0000); // 0.5 in Q1.23
    begin
      logic signed [DW-1:0] e;
      longint y0 = 1000, d0 = 5000;
      longint ysec_expect, e_expect;
      submit(y0, d0, e);
      ysec_expect = sat24((y0 * 32'sh40_0000) >>> 23); // 0.5 * 1000 = 500
      e_expect = sat24(d0 - ysec_expect);
      check("single-tap0 e uses most-recent y", e, e_expect[23:0]);
    end

    if (errors == 0) $display("SECONDARY_PATH_FIR_PASS");
    else $display("SECONDARY_PATH_FIR_FAIL: %0d error(s)", errors);
    $finish;
  end
endmodule
