`timescale 1ns/1ps
// Unit test for i2s_playback_stream.sv's MM2S-to-audio_clk sample decode.
// Each 64-bit AXI beat packs stereo samples into two 32-bit-aligned slots
// (left in bits [23:0], right in bits [55:32]) -- see
// docs/phase5_synthetic_verification.md and sw/i2s_wav_tool.c's cmd_play,
// which encode exactly the same way. Also exercises the FIFO-empty
// ("starvation") case, which the module reports as fifo_underflow while
// holding the last sample, and confirms s_tready correctly backpressures
// once the FIFO is full.
module tb_i2s_playback_stream;
  localparam int DW = 24;
  localparam int N = 10; // must stay within the FIFO's 16-entry depth: the
                          // decode-order test pushes all N beats before any
                          // frame_tick drains them (only the one automatic
                          // "read ahead at startup" pop happens for free).
  bit clk = 0; always #6.25 clk = ~clk;                          // pl_clk, 80 MHz
  bit audio_clk = 0; always #20.345052083 audio_clk = ~audio_clk; // ~24.576 MHz

  logic rst_n = 0, audio_rst_n = 0, enable = 0, frame_tick = 0;
  logic [63:0] s_tdata = 0;
  logic s_tvalid = 0;
  wire s_tready;
  wire signed [DW-1:0] sample_left, sample_right;
  wire sample_valid, fifo_overflow, fifo_underflow;

  i2s_playback_stream #(.DW(DW)) dut (
    .clk(clk), .rst_n(rst_n), .enable(enable),
    .s_tdata(s_tdata), .s_tvalid(s_tvalid), .s_tready(s_tready),
    .audio_clk(audio_clk), .audio_rst_n(audio_rst_n), .frame_tick(frame_tick),
    .sample_left(sample_left), .sample_right(sample_right), .sample_valid(sample_valid),
    .fifo_overflow(fifo_overflow), .fifo_underflow(fifo_underflow)
  );

  // Pack one stereo beat the same way sw/i2s_wav_tool.c's cmd_play and
  // fpga_top.sv's playback route do: left in [23:0], right in [55:32].
  function automatic [63:0] pack(input logic signed [DW-1:0] l, input logic signed [DW-1:0] r);
    pack = {8'b0, r[DW-1:0], 8'b0, l[DW-1:0]};
  endfunction

  // Push one beat, blocking (holding s_tvalid) until s_tready accepts it --
  // a compliant AXI-Stream master never writes past backpressure.
  task automatic push(input logic signed [DW-1:0] l, input logic signed [DW-1:0] r);
    @(negedge clk);
    s_tdata = pack(l, r); s_tvalid = 1;
    while (!s_tready) @(negedge clk);
    @(negedge clk); s_tvalid = 0;
  endtask

  // Pulse frame_tick for exactly one audio_clk cycle.
  task automatic tick;
    @(negedge audio_clk); frame_tick = 1;
    @(negedge audio_clk); frame_tick = 0;
  endtask

  logic signed [DW-1:0] exp_left[0:N-1], exp_right[0:N-1];

  task automatic check(input int i);
    if (!sample_valid) $fatal(1, "sample_valid low at sample %0d", i);
    if (sample_left !== exp_left[i] || sample_right !== exp_right[i])
      $fatal(1, "decode mismatch at %0d: got L=%06h/R=%06h expected L=%06h/R=%06h",
             i, sample_left, sample_right, exp_left[i], exp_right[i]);
    if (fifo_underflow) $fatal(1, "unexpected underflow at sample %0d", i);
  endtask

  initial begin
    // Deterministic pattern covering the sign-extension boundary values,
    // plus pseudo-random fill for the rest.
    exp_left[0]  = 24'h7fffff; exp_right[0] = 24'h800000;
    exp_left[1]  = 24'h800000; exp_right[1] = 24'h7fffff;
    for (int i = 2; i < N; i++) begin
      exp_left[i]  = $random;
      exp_right[i] = $random;
    end

    rst_n = 0; audio_rst_n = 0; enable = 0;
    repeat (5) @(negedge clk); rst_n = 1;
    repeat (5) @(negedge audio_clk); audio_rst_n = 1;
    enable = 1;

    // --- Push all N beats, then let the CDC settle. ---
    for (int i = 0; i < N; i++) push(exp_left[i], exp_right[i]);
    repeat (10) @(negedge audio_clk);

    // Sample 0 is already latched by the "read ahead at startup" path
    // (fifo_rd_en fires whenever !sample_valid, with no frame_tick needed),
    // so it must be checked before any explicit tick.
    check(0);

    // Each subsequent frame_tick advances exactly one sample.
    for (int i = 1; i < N; i++) begin
      tick;
      @(negedge audio_clk);
      check(i);
    end

    // --- Starvation: FIFO now empty. The next tick must report
    // fifo_underflow and hold the last sample rather than corrupt it.
    // fifo_underflow is a combinational pulse tied directly to frame_tick,
    // so it must be sampled while frame_tick is still asserted (mid-pulse,
    // right after the posedge it drives), not after tick() has already
    // cleared frame_tick back to 0 -- unlike sample_left/sample_right/
    // sample_valid, which are registered and stay valid afterward.
    @(negedge audio_clk); frame_tick = 1;
    @(posedge audio_clk); #1;
    if (!fifo_underflow) $fatal(1, "expected fifo_underflow once the FIFO ran dry");
    if (sample_left !== exp_left[N-1] || sample_right !== exp_right[N-1])
      $fatal(1, "held sample corrupted after underflow");
    @(negedge audio_clk); frame_tick = 0;

    // --- Backpressure: fill all 16 FIFO entries (no draining, since
    // sample_valid is already 1 so the read-ahead path stays quiet) and
    // confirm s_tready deasserts exactly once full. ---
    for (int i = 0; i < 16; i++) begin
      if (!s_tready) $fatal(1, "s_tready dropped before FIFO full (entry %0d)", i);
      push(i[DW-1:0], ~i[DW-1:0]);
    end
    @(negedge clk);
    if (s_tready) $fatal(1, "s_tready still high once the FIFO should be full");

    $display("PHASE5_PLAYBACK_STREAM_PASS samples=%0d", N);
    $finish;
  end
  initial begin #1ms; $fatal(1, "tb_i2s_playback_stream timeout"); end
endmodule
