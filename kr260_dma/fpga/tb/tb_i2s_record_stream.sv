`timescale 1ns/1ps
// Unit test for i2s_record_stream.sv, mirroring
// fpga/audio_dma/tb/phase5/tb_i2s_playback_stream.sv's structure but for the
// reverse (audio_clk -> pl_clk) direction: pushes N samples on the audio_clk
// side (one per sample_valid pulse, as i2s_rx.sv's frame_valid would), then
// drains them as AXI4-Stream beats on the pl_clk side, checking the {left,
// right} packing matches i2s_playback_stream's own convention (left in
// [23:0], right in [55:32]) so the same host-side unpacking works for
// record as encoding does for playback.
module tb_i2s_record_stream;
  localparam int DW = 24;
  localparam int N = 10; // within the FIFO's 16-entry depth.

  bit audio_clk = 0; always #20.345052083 audio_clk = ~audio_clk; // ~24.576 MHz
  bit clk = 0; always #6.25 clk = ~clk;                           // pl_clk, 80 MHz

  logic audio_rst_n = 0, rst_n = 0, enable = 0;
  logic signed [DW-1:0] sample_left = 0, sample_right = 0;
  logic sample_valid = 0, anc_active = 0;
  wire [63:0] m_tdata;
  wire m_tvalid, m_tlast;
  logic m_tready = 0;
  wire fifo_overflow, fifo_underflow;

  i2s_record_stream #(.DW(DW)) dut (
    .audio_clk(audio_clk), .audio_rst_n(audio_rst_n),
    .sample_left(sample_left), .sample_right(sample_right), .sample_valid(sample_valid),
    .anc_active(anc_active),
    .clk(clk), .rst_n(rst_n), .enable(enable),
    .m_tdata(m_tdata), .m_tvalid(m_tvalid), .m_tready(m_tready), .m_tlast(m_tlast),
    .fifo_overflow(fifo_overflow), .fifo_underflow(fifo_underflow)
  );

  task automatic push_sample(input logic signed [DW-1:0] l, input logic signed [DW-1:0] r);
    @(negedge audio_clk);
    sample_left = l; sample_right = r; sample_valid = 1;
    @(negedge audio_clk); sample_valid = 0;
  endtask

  // Pop one beat, blocking (holding m_tready) until m_tvalid asserts -- a
  // compliant AXI-Stream slave never assumes a beat is ready before then.
  task automatic pop(output logic signed [DW-1:0] l, output logic signed [DW-1:0] r,
                     output logic marker);
    // Observe and capture the CURRENTLY held beat first, with m_tready
    // still low -- the DUT read-aheads and holds a beat on m_tvalid before
    // any consumer asserts ready (same philosophy as
    // i2s_playback_stream.sv), so asserting m_tready before capturing would
    // let the very posedge that "wait for m_tvalid" resolves on also
    // complete the handshake and advance m_tdata to the next beat, one step
    // too late for a negedge-aligned capture to ever see this one.
    @(negedge clk);
    while (!m_tvalid) @(negedge clk);
    l = m_tdata[DW-1:0];
    r = m_tdata[32+DW-1:32];
    marker = m_tdata[24];
    if (!m_tlast) $fatal(1, "m_tlast must be asserted on every beat");
    // Now formally consume it: one cycle of m_tready high spans exactly one
    // posedge, completing the handshake and letting the DUT advance.
    m_tready = 1;
    @(negedge clk);
    m_tready = 0;
  endtask

  logic signed [DW-1:0] exp_left[0:N-1], exp_right[0:N-1];

  initial begin
    exp_left[0]  = 24'h7fffff; exp_right[0] = 24'h800000;
    exp_left[1]  = 24'h800000; exp_right[1] = 24'h7fffff;
    for (int i = 2; i < N; i++) begin
      exp_left[i]  = $random;
      exp_right[i] = $random;
    end

    repeat (5) @(negedge audio_clk); audio_rst_n = 1;
    repeat (5) @(negedge clk); rst_n = 1;
    enable = 1;
    repeat (3) @(negedge audio_clk); // cross record enable into audio domain

    // --- Push all N samples on the audio_clk side first. ---
    for (int i = 0; i < N; i++) begin
      anc_active = (i >= N/2);
      push_sample(exp_left[i], exp_right[i]);
    end
    repeat (10) @(negedge clk);

    // --- Drain them on the pl_clk side and check order/packing. ---
    for (int i = 0; i < N; i++) begin
      logic signed [DW-1:0] l, r;
      logic marker;
      pop(l, r, marker);
      if (marker !== (i >= N/2))
        $fatal(1, "ANC marker mismatch at %0d", i);
      if (l !== exp_left[i] || r !== exp_right[i])
        $fatal(1, "decode mismatch at %0d: got L=%06h/R=%06h expected L=%06h/R=%06h",
               i, l, r, exp_left[i], exp_right[i]);
    end

    // --- Idle: no more samples queued. m_tvalid must stay low (this
    // consumer has no periodic reference to flag "underflow" against, so
    // fifo_underflow is always 0 -- see i2s_record_stream.sv's header
    // comment). ---
    m_tready = 1;
    repeat (5) @(negedge clk);
    if (m_tvalid) $fatal(1, "m_tvalid asserted with nothing queued");
    if (fifo_underflow) $fatal(1, "fifo_underflow must always read 0 for this module");
    m_tready = 0;

    // --- Backpressure/overflow: fill all 16 FIFO entries without draining
    // (m_tready held low) and confirm the 17th write is reported as an
    // overflow while the FIFO itself stays intact. fifo_overflow is a
    // combinational pulse tied to the write attempt (like
    // i2s_playback_stream.sv's fifo_underflow), so it must be sampled while
    // sample_valid is still asserted, not after push_sample() has already
    // cleared it.
    for (int i = 0; i < 16; i++) push_sample(i[DW-1:0], ~i[DW-1:0]);
    @(negedge audio_clk);
    sample_left = 24'h5; sample_right = 24'ha; sample_valid = 1;
    @(posedge audio_clk); #1;
    if (!fifo_overflow) $fatal(1, "expected fifo_overflow once the FIFO is full");
    @(negedge audio_clk); sample_valid = 0;

    // Once capture is disabled, further ADC frames must not fill or
    // overflow the FIFO while software writes the completed WAV files.
    enable = 0;
    repeat (3) @(negedge audio_clk);
    @(negedge audio_clk);
    sample_valid = 1;
    @(posedge audio_clk); #1;
    if (fifo_overflow) $fatal(1, "disabled recorder still writes FIFO");
    @(negedge audio_clk); sample_valid = 0;

    $display("I2S_RECORD_STREAM_PASS samples=%0d", N);
    $finish;
  end
  initial begin #1ms; $fatal(1, "tb_i2s_record_stream timeout"); end
endmodule
