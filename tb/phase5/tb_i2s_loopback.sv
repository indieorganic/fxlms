`timescale 1ns/1ps
// Verifies the actual RX -> loopback mux -> TX signal path used by
// rtl/fpga_top.sv's LOOPBACK_CTRL feature (loopback_active/
// loopback_sample_q23/dac_tx_left_q23/dac_tx_right_q23), by driving the
// physical ADC serial input with known boundary/pattern values and
// independently decoding the physical DAC serial output. This checks the
// mux end-to-end for truncation, clipping, or a channel mixup -- unlike
// tb_phase5_i2s.sv, which only exercises i2s_rx and i2s_tx separately
// (each against its own independently-generated pattern), never RX's
// decoded output actually feeding TX's input.
module tb_i2s_loopback;
  bit clk = 0; always #20.345052083 clk = ~clk;
  logic rst = 0;
  wire m, b, lr, rise, fall, adc_sdata, dac_sdata, frame_valid;
  wire [4:0] pos;
  logic signed [23:0] send_left = 0, send_right = 0;
  wire signed [23:0] adc_left_q23, adc_right_q23;

  audio_clk_gen gen(clk, rst, m, b, lr, rise, fall, pos);
  i2s_rx rx(clk, rst, lr, rise, pos, adc_sdata, adc_left_q23, adc_right_q23, frame_valid);

  // Exact replica of fpga_top.sv's loopback mux. audio_ch_swap/invert are
  // tied off here -- an orthogonal, separately-testable per-cable
  // correction, not part of this check.
  logic loopback_error_select = 0;
  wire signed [23:0] loopback_sample_q23 = loopback_error_select ? adc_right_q23 : adc_left_q23;
  wire signed [23:0] dac_left_q23 = loopback_sample_q23;
  wire signed [23:0] dac_right_q23 = loopback_sample_q23;

  i2s_tx tx(clk, rst, lr, fall, pos, dac_left_q23, dac_right_q23, dac_sdata);

  // ADC-side serial driver: send (send_left, send_right) using the DUT's
  // own bit_pos/lrclk reference directly, so this can't drift out of sync
  // with the modules under test.
  assign adc_sdata = (pos >= 1 && pos <= 24) ?
                      (lr ? send_right[24 - pos] : send_left[24 - pos]) : 1'b0;

  // DAC-side serial decoder: reconstruct the transmitted stereo pair once
  // per frame, independent of the DUT's own internals.
  logic [23:0] dac_shift = 0, decoded_left = 0, decoded_right = 0;
  always @(posedge b) if (rst) begin
    if (pos >= 1 && pos <= 24) begin
      dac_shift = {dac_shift[22:0], dac_sdata};
      if (pos == 24) begin
        if (!lr) decoded_left = dac_shift; else decoded_right = dac_shift;
      end
    end
  end

  task automatic check(input logic signed [23:0] l, input logic signed [23:0] r,
                        input bit err_select, input string label);
    logic signed [23:0] expected;
    loopback_error_select = err_select;
    send_left = l; send_right = r;
    #500000; // let the mux/serdes settle across several frames
    expected = err_select ? r : l;
    if (decoded_left !== expected || decoded_right !== expected)
      $fatal(1, "%s: expected L=%06h/R=%06h (both = %06h) got L=%06h/R=%06h",
             label, expected, expected, expected, decoded_left, decoded_right);
  endtask

  initial begin
    rst = 0; repeat (5) @(negedge clk); rst = 1;
    send_left = 0; send_right = 0;
    #500000;

    // Boundary values on the selected channel, with a distinct decoy value
    // on the unselected channel -- catches truncation/clipping as well as
    // an accidental channel swap.
    check(24'h7fffff, 24'h000001, 1'b0, "max-positive/ref");
    check(24'h800000, 24'h000001, 1'b0, "max-negative/ref");
    check(24'h555555, 24'haaaaaa, 1'b0, "alt-pattern/ref");
    check(24'h000000, 24'hffffff, 1'b0, "zero/ref");
    check(24'h000001, 24'h7fffff, 1'b1, "max-positive/err");
    check(24'h000001, 24'h800000, 1'b1, "max-negative/err");
    check(24'haaaaaa, 24'h555555, 1'b1, "alt-pattern/err");
    check(24'hffffff, 24'h000000, 1'b1, "zero/err");

    $display("PHASE5_LOOPBACK_MUX_PASS");
    $finish;
  end
  initial begin #10ms; $fatal(1, "tb_i2s_loopback timeout"); end
endmodule
