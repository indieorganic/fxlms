`timescale 1ns/1ps
// Verifies i2s2_axis_engine.sv at the kr260_dma project's 48kHz-scaled
// clock (~24.575848MHz = 512*48kHz), not the 44.1kHz rate its header
// comment describes (that comment is stale -- see the fix alongside this
// file: the module's internal counter is purely axis_clk-relative, with
// no absolute-time or 44.1kHz-specific constant, so it should produce a
// correct 512fs/64fs I2S output at whatever rate axis_clk implies).
// Adapted from the fxlms project's tb_i2s2_loopback_engine.sv (which
// checks the same module at its original 44.1kHz rate) -- same direct
// RX-to-TX loopback wiring and decode approach, different clock only.
module tb_i2s2_axis_engine_48khz;
  bit axis_clk = 0; always #20.345177665 axis_clk = ~axis_clk; // ~24.575848MHz, matches clk_wiz_audio

  logic axis_resetn = 0;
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

  assign tx_axis_data  = rx_axis_data;
  assign tx_axis_valid = rx_axis_valid;
  assign tx_axis_last  = rx_axis_last;
  assign rx_axis_ready = tx_axis_ready;

  logic signed [23:0] send_left = 0, send_right = 0;
  wire [4:0] slot = dut.count[7:3];
  assign rx_sdin = (slot >= 1 && slot <= 24) ?
                   (dut.lrck ? send_right[24 - slot] : send_left[24 - slot]) : 1'b0;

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

  // Independently measure the actual LRCK period against a 48kHz
  // expectation (20833.33ns), not just trust the divide-by-512 math.
  realtime last_lrck_edge = 0;
  real measured_period_ns;
  always @(posedge tx_lrck) begin
    if (last_lrck_edge != 0) measured_period_ns = $realtime - last_lrck_edge;
    last_lrck_edge = $realtime;
  end

  task automatic settle_and_check(input logic signed [23:0] l, input logic signed [23:0] r,
                                   input logic signed [23:0] expect_l, input logic signed [23:0] expect_r,
                                   input string label);
    send_left = l; send_right = r;
    repeat (6) @(negedge tx_lrck);
    if (decoded_left !== expect_l || decoded_right !== expect_r)
      $fatal(1, "%s: expected L=%06h/R=%06h got L=%06h/R=%06h",
             label, expect_l, expect_r, decoded_left, decoded_right);
  endtask

  initial begin
    repeat (10) @(negedge axis_clk);
    axis_resetn = 1;

    settle_and_check(24'h7fffff, 24'h000001, 24'h7fffff, 24'h000001, "unity/max-positive");
    settle_and_check(24'h800000, 24'hffffff, 24'h800000, 24'hffffff, "unity/max-negative");
    settle_and_check(24'h555555, 24'haaaaaa, 24'h555555, 24'haaaaaa, "unity/alt-pattern");

    // 48kHz LRCK period is 1/48000 s = 20833.33ns; allow +-0.1% for the
    // MMCM's own ~0.0002% frequency error plus simulation rounding.
    if (measured_period_ns < 20812.5 || measured_period_ns > 20854.2)
      $fatal(1, "LRCK period %0.3fns is not ~20833.33ns (48kHz)", measured_period_ns);

    $display("PHASE5_I2S2_ENGINE_48KHZ_PASS lrck_period_ns=%0.3f", measured_period_ns);
    $finish;
  end
  initial begin #5ms; $fatal(1, "tb_i2s2_axis_engine_48khz timeout"); end
endmodule
