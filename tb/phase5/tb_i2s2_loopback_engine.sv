`timescale 1ns/1ps
// Verifies the ported LOOPBACK_CTRL chain (i2s2_axis_engine.sv ->
// axis_volume_controller.sv -> back into i2s2_axis_engine.sv, exactly as
// wired in fpga_top.sv) end-to-end: drives the physical RX serial input
// with known stereo values using the DUT's own count/lrck reference
// (so this can't drift out of sync, matching tb_i2s_loopback.sv's
// approach), and independently decodes the physical TX serial output.
// At full volume (4'hF) the ported volume multiplier is exactly unity
// (15*2^24/15 == 2^24, no rounding), so decoded output must equal the
// driven input bit-exactly once the AXI-Stream pipeline has settled; at
// zero volume, output must be exactly zero.
module tb_i2s2_loopback_engine;
  bit axis_clk = 0; always #22.133705650 axis_clk = ~axis_clk; // ~22.589981MHz, matches clk_wiz_loopback

  logic axis_resetn = 0;
  logic [3:0] volume = 4'hF;

  wire [23:0] rx_axis_data, tx_axis_data;
  wire rx_axis_valid, rx_axis_ready, rx_axis_last;
  wire tx_axis_valid, tx_axis_ready, tx_axis_last;
  wire tx_mclk, tx_lrck, tx_sclk, tx_sdout;
  wire rx_mclk, rx_lrck, rx_sclk;
  wire rx_sdin;

  i2s2_axis_engine dut (
    .axis_clk(axis_clk), .axis_resetn(axis_resetn),
    .tx_axis_s_data(tx_axis_data), .tx_axis_s_valid(tx_axis_valid),
    .tx_axis_s_ready(tx_axis_ready), .tx_axis_s_last(tx_axis_last),
    .rx_axis_m_data(rx_axis_data), .rx_axis_m_valid(rx_axis_valid),
    .rx_axis_m_ready(rx_axis_ready), .rx_axis_m_last(rx_axis_last),
    .tx_mclk(tx_mclk), .tx_lrck(tx_lrck), .tx_sclk(tx_sclk), .tx_sdout(tx_sdout),
    .rx_mclk(rx_mclk), .rx_lrck(rx_lrck), .rx_sclk(rx_sclk), .rx_sdin(rx_sdin)
  );

  axis_volume_controller #(.VOL_WIDTH(4), .DATA_WIDTH(24)) vc (
    .clk(axis_clk), .volume(volume),
    .s_axis_data(rx_axis_data), .s_axis_valid(rx_axis_valid),
    .s_axis_ready(rx_axis_ready), .s_axis_last(rx_axis_last),
    .m_axis_data(tx_axis_data), .m_axis_valid(tx_axis_valid),
    .m_axis_ready(tx_axis_ready), .m_axis_last(tx_axis_last)
  );

  // Drive rx_sdin using the DUT's own count/lrck reference, one bit per
  // slot (count[7:3]), MSB-first, matching i2s2_axis_engine.sv's own
  // framing (bit_pos 1..24 carry the sample, MSB first).
  logic signed [23:0] send_left = 0, send_right = 0;
  wire [4:0] slot = dut.count[7:3];
  assign rx_sdin = (slot >= 1 && slot <= 24) ?
                   (dut.lrck ? send_right[24 - slot] : send_left[24 - slot]) : 1'b0;

  // Decode tx_sdout on the DUT's own sclk, mirroring tb_phase5_i2s.sv's
  // shift-register decode pattern.
  logic [23:0] shift = 0;
  logic signed [23:0] decoded_left = 0, decoded_right = 0;
  always @(posedge tx_sclk) begin
    if (slot >= 1 && slot <= 24) begin
      shift = {shift[22:0], tx_sdout};
      if (slot == 24) begin
        if (dut.lrck) decoded_right = shift;
        else decoded_left = shift;
      end
    end
  end

  task automatic settle_and_check(input logic signed [23:0] l, input logic signed [23:0] r,
                                   input logic signed [23:0] expect_l, input logic signed [23:0] expect_r,
                                   input string label);
    send_left = l; send_right = r;
    // Several full LRCK periods (512 axis_clk cycles each) to flush the
    // AXI-Stream pipeline and let steady-state decode settle.
    repeat (6) @(negedge tx_lrck);
    if (decoded_left !== expect_l || decoded_right !== expect_r)
      $fatal(1, "%s: expected L=%06h/R=%06h got L=%06h/R=%06h",
             label, expect_l, expect_r, decoded_left, decoded_right);
  endtask

  initial begin
    repeat (10) @(negedge axis_clk);
    axis_resetn = 1;

    // Full volume: exact unity multiplier (15*2^24/15 == 2^24), so
    // decoded output must equal the driven input bit-exactly.
    volume = 4'hF;
    settle_and_check(24'h7fffff, 24'h000001, 24'h7fffff, 24'h000001, "unity/max-positive");
    settle_and_check(24'h800000, 24'hffffff, 24'h800000, 24'hffffff, "unity/max-negative");
    settle_and_check(24'h555555, 24'haaaaaa, 24'h555555, 24'haaaaaa, "unity/alt-pattern");

    // Zero volume: multiplier is exactly zero, output must be muted.
    volume = 4'h0;
    settle_and_check(24'h7fffff, 24'h7fffff, 24'h000000, 24'h000000, "mute");

    $display("PHASE5_I2S2_LOOPBACK_ENGINE_PASS");
    $finish;
  end
  initial begin #5ms; $fatal(1, "tb_i2s2_loopback_engine timeout"); end
endmodule
