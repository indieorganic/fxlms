`timescale 1ns/1ps
// Verifies audio_dac_cdc_upsample.sv's core claim: crossing from a write
// domain ticking at ~24kHz to an independent read domain ticking at
// ~48kHz produces a clean upsample -- every written sample is read back
// (never dropped, never reordered, never stalled) -- using genuinely
// free-running, non-integer-related clocks (matching the real
// clk_wiz_0/clk_wiz_1 frequencies), not a single shared clock.
module tb_audio_dac_cdc_upsample;
  localparam int DW = 24;

  bit wr_clk = 0; always #20.345052083 wr_clk = ~wr_clk; // ~24.575163MHz
  bit rd_clk = 0; always #10.169491525 rd_clk = ~rd_clk; // ~49.166667MHz
  logic wr_rst_n = 0, rd_rst_n = 0;

  // Frame boundaries: one wr_valid every 1024 wr_clk cycles (mirrors
  // audio_clk_gen.sv's ctr[9] LRCLK boundary), one frame_tick every 1024
  // rd_clk cycles -- same convention, independent counters. Non-blocking
  // throughout, matching this project's own RTL convention, since
  // wr_valid/frame_tick are read combinationally by other always blocks
  // reacting to the same clock edge.
  logic [9:0] wr_ctr = 0, rd_ctr = 0;
  wire wr_valid = (wr_ctr == 10'd0);
  wire frame_tick = (rd_ctr == 10'd0);
  always @(posedge wr_clk) if (!wr_rst_n) wr_ctr <= 0; else wr_ctr <= wr_ctr + 10'd1;
  always @(posedge rd_clk) if (!rd_rst_n) rd_ctr <= 0; else rd_ctr <= rd_ctr + 10'd1;

  logic signed [DW-1:0] wr_left = 0, wr_right = 0;
  wire signed [DW-1:0] rd_left, rd_right;
  wire fifo_overflow, fifo_underflow;

  audio_dac_cdc_upsample #(.DW(DW)) dut (
    .wr_clk(wr_clk), .wr_rst_n(wr_rst_n),
    .wr_left(wr_left), .wr_right(wr_right), .wr_valid(wr_valid),
    .rd_clk(rd_clk), .rd_rst_n(rd_rst_n), .frame_tick(frame_tick),
    .rd_left(rd_left), .rd_right(rd_right),
    .fifo_overflow(fifo_overflow), .fifo_underflow(fifo_underflow)
  );

  // Drive an incrementing (left) / bitwise-complement (right) pattern once
  // per write frame, so a drop, duplicate-past-hold, or reorder shows up
  // immediately as a value/repeat-count mismatch.
  int wr_count = 0;
  always @(posedge wr_clk) begin
    if (!wr_rst_n) begin
      wr_left <= 0; wr_right <= 0; wr_count <= 0;
    end else if (wr_valid) begin
      wr_left <= wr_count[DW-1:0];
      wr_right <= ~wr_count[DW-1:0];
      wr_count <= wr_count + 1;
    end
  end

  // Sample rd_left/rd_right one rd_clk after each frame_tick (the FIFO's
  // registered read updates combinationally off the tick, so settle one
  // cycle before checking).
  logic frame_tick_d1 = 0;
  always @(posedge rd_clk) frame_tick_d1 <= rd_rst_n && frame_tick;

  // The two clocks are only approximately 2:1 -- like the real MMCMs,
  // they are not frequency-locked, so the hold count is usually 2 TX
  // frames but occasionally 1 or 3 as the domains' relative phase slowly
  // drifts (the FIFO's slack absorbs this losslessly, same as real
  // hardware). What must hold regardless: the hold count stays bounded
  // (no stall), every transition steps the sequence by exactly +1 (no
  // drop, no duplicate-then-skip, no reorder), and left/right stay
  // complementary.
  logic signed [DW-1:0] last_seen = 0;
  int repeat_count = 0;
  int transitions = 0;
  bit first_tick_seen = 0;
  // Before the very first real write ever lands, rd_left/rd_right still
  // hold their reset default (0/0) -- not yet a genuine complementary
  // pair. That default is otherwise unreachable (a real pair is never
  // (0, ~0=0)), so it doubles as an unambiguous "no data yet" sentinel.
  always @(posedge rd_clk) begin
    if (!rd_rst_n) begin
      first_tick_seen <= 0; repeat_count <= 0; transitions <= 0;
    end else if (frame_tick_d1 && !(rd_left === '0 && rd_right === '0)) begin
      if (rd_right !== ~rd_left)
        $fatal(1, "left/right channel mismatch: L=%0d R=%0d", rd_left, rd_right);
      if (fifo_overflow) $fatal(1, "unexpected fifo_overflow");

      if (!first_tick_seen) begin
        first_tick_seen <= 1;
        last_seen <= rd_left;
        repeat_count <= 1;
      end else if (rd_left === last_seen) begin
        repeat_count <= repeat_count + 1;
        if (repeat_count > 3)
          $fatal(1, "sample %0d held for >3 TX frames -- CDC stalled", last_seen);
      end else begin
        if (repeat_count < 1 || repeat_count > 3)
          $fatal(1, "sample %0d held for %0d TX frames (expected 1-3)", last_seen, repeat_count);
        if (rd_left !== (last_seen + 24'sd1))
          $fatal(1, "sequence break: %0d -> %0d (expected %0d)", last_seen, rd_left, last_seen + 1);
        transitions <= transitions + 1;
        last_seen <= rd_left;
        repeat_count <= 1;
      end
    end
  end

  initial begin
    repeat (5) @(negedge wr_clk); wr_rst_n = 1;
    repeat (5) @(negedge rd_clk); rd_rst_n = 1;
    wait (transitions >= 200);
    $display("PHASE5_DAC_CDC_UPSAMPLE_PASS transitions=%0d", transitions);
    $finish;
  end
  initial begin #20ms; $fatal(1, "tb_audio_dac_cdc_upsample timeout"); end
endmodule
