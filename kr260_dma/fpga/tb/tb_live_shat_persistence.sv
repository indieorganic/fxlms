`timescale 1ns/1ps
// Regression test for a real, longstanding bug found while investigating
// why `kr260_anc_tool live -s shat.hex` produced dac_peak_q23=0 forever on
// real hardware: `cmd_live()`'s first action is `safe_init()`, which
// pulses CW_DMA_RESET -- resetting the whole shared FxLMS core (a walking
// clear that zeroes `shat` along with everything else, see
// anc_fxlms_24k_bram.sv's CLR_ALL state). The original code (present
// verbatim in the very first kr260_axil_tool.c too, not something Stage C
// introduced) loaded `shat` in software BEFORE calling cmd_live(), so the
// coefficients were always wiped before `live` ever processed a sample:
// with shat=0, xf_hist=dot(shat,x_hist) is always 0, so every w_ctrl
// update term (mu*e*xf) is 0, so the adaptive filter can never move off
// zero and y_out stays exactly 0 forever, regardless of the actual input
// signal. Fixed by loading shat inside cmd_live(), after safe_init()
// returns (ample margin: safe_init()'s own two delay_ms(1) calls take
// ~2ms, while the hardware's post-reset walking-clear, CTRL_LEN=1050
// cycles at ~100MHz, completes in ~10.5us).
//
// This test reproduces the fix's precondition directly at the RTL level
// (load shat only once fxlms_core_arbiter's core has returned to idle
// after reset, matching kr260_anc_tool.c's corrected ordering) and
// cross-checks every sample's core_y_out against an inline bit-exact
// software oracle (the same math as matlab/investigate_live_zero_output.m
// and tb_phase5_serial.sv's own oracle) fed the real
// shat_final_q23_hex.txt / x_q23_int.txt / d_q23_int.txt content. If a
// future change reintroduces the load-before-reset bug (or any other
// issue that stops shat from surviving into a live session), y_out will
// incorrectly stay at 0 while the oracle's grows, and this test fails.
module tb_live_shat_persistence;
  localparam int PATH_LEN = 750;
  localparam int CTRL_LEN = 1050;
  localparam int NSAMP = 2000;

  bit pl_clk = 0, audio_clk = 0;
  always #5.00005 pl_clk = ~pl_clk;
  always #20.345052083 audio_clk = ~audio_clk;

  logic rst_n = 0;

  logic enable = 0;
  logic load_shat = 0;
  logic [$clog2(PATH_LEN)-1:0] shat_load_addr = 0;
  logic signed [23:0] shat_load_data = 0;

  wire tick, start_anc, start_id, err_valid, id_done, idle, yvalid;
  wire signed [23:0] xin, ein, probe, mic, y;
  wire [31:0] completed;

  logic signed [23:0] adc_left_q23 = 0, adc_right_q23 = 0;
  logic adc_frame_valid = 0;
  wire signed [23:0] y_out_audio;
  wire y_out_audio_valid;
  wire [63:0] rec_data; wire [7:0] rec_keep; wire rec_last, rec_valid;
  logic rec_ready = 1;
  wire busy, sample_valid, ao, au, dover, du;
  wire [31:0] drops;

  fxlms_live_stream #(.DW(24), .PATH_LEN(PATH_LEN), .CTRL_LEN(CTRL_LEN)) live_i (
    .clk(pl_clk), .rst_n(rst_n), .enable(enable),
    .audio_clk(audio_clk), .audio_rst_n(rst_n),
    .adc_left_q23(adc_left_q23), .adc_right_q23(adc_right_q23), .adc_frame_valid(adc_frame_valid),
    .y_out_audio(y_out_audio), .y_out_audio_valid(y_out_audio_valid),
    .m_tdata(rec_data), .m_tkeep(rec_keep), .m_tlast(rec_last), .m_tvalid(rec_valid), .m_tready(rec_ready),
    .capture_drop_count(drops),
    .busy(busy), .sample_valid(sample_valid),
    .adc_fifo_overflow(ao), .adc_fifo_underflow(au), .dac_fifo_overflow(dover), .dac_fifo_underflow(du),
    .id_enable(1'b0), .record_source_raw(1'b0),
    .core_id_done(id_done), .core_start_id(start_id), .core_probe_in(probe), .core_mic_in(mic),
    .id_completed(completed),
    .core_sample_tick(tick), .core_start_anc(start_anc),
    .core_x_in(xin), .core_err_in(ein), .core_err_valid(err_valid),
    .core_idle(idle), .core_y_out(y), .core_y_valid(yvalid)
  );

  fxlms_core_arbiter #(.DW(24), .PATH_LEN(PATH_LEN), .CTRL_LEN(CTRL_LEN)) arb_i (
    .clk(pl_clk), .rst_n(rst_n), .mode(2'd2),
    .load_shat(load_shat), .shat_load_addr(shat_load_addr), .shat_load_data(shat_load_data),
    .p3_sample_tick(1'b0), .p4_sample_tick(1'b0), .p5_sample_tick(tick),
    .p3_start_anc(1'b0), .p4_start_anc(1'b0), .p5_start_anc(start_anc),
    .p3_x_in('0), .p4_x_in('0), .p5_x_in(xin),
    .p3_err_in('0), .p4_err_in('0), .p5_err_in(ein),
    .p3_err_valid(1'b1), .p4_err_valid(1'b1), .p5_err_valid(err_valid),
    .p5_start_id(start_id), .p5_probe_in(probe), .p5_mic_in(mic), .id_done(id_done),
    .shat_read_addr('0), .shat_read_data(), .idle(idle), .y_out(y), .y_valid(yvalid)
  );

  wire signed [23:0] dac_left_q23, dac_right_q23;
  wire saturated;
  audio_output_stage #(.DW(24)) out_stage_i (
    .audio_clk(audio_clk), .audio_rst_n(rst_n),
    .y_in(y_out_audio), .y_in_valid(y_out_audio_valid),
    .gain_q23(24'sd8388607), .limiter_threshold_q23(24'h7FFFFF),
    .mute(1'b0), .force_mute(1'b0), .gain_ramp_step(8'd0),
    .dac_left_q23(dac_left_q23), .dac_right_q23(dac_right_q23), .saturated(saturated)
  );

  wire [23:0] dac_peak_q23;
  peak_meter #(.DW(24)) dac_peak_i (
    .clk(audio_clk), .rst_n(rst_n),
    .sample_in(dac_left_q23), .sample_valid(y_out_audio_valid), .peak_q23(dac_peak_q23)
  );

  logic signed [23:0] xvec [0:NSAMP-1];
  logic signed [23:0] dvec [0:NSAMP-1];
  logic signed [23:0] shat_init [0:PATH_LEN-1];

  // Inline bit-exact software oracle -- same math as
  // matlab/investigate_live_zero_output.m / phase5_math_pkg.sv.
  function automatic longint signed sat(input longint signed v);
    if (v > 8388607) return 8388607;
    if (v < -8388608) return -8388608;
    return v;
  endfunction
  function automatic longint signed mulq(input longint signed a, b);
    return sat((a*b) >>> 23);
  endfunction

  longint signed wh [0:CTRL_LEN-1];
  longint signed xh [0:CTRL_LEN-1];
  longint signed fh [0:CTRL_LEN-1];
  longint signed sh [0:PATH_LEN-1];
  int n_accepted = 0;
  longint signed expected_y;
  int first_mismatch = -1;

  always @(negedge pl_clk) begin
    if (rst_n && tick) begin
      for (int k = CTRL_LEN-1; k > 0; k--) begin xh[k] = xh[k-1]; fh[k] = fh[k-1]; end
      xh[0] = longint'(xin);
      begin
        longint signed acc, xf;
        acc = 0; xf = 0;
        for (int k = 0; k < CTRL_LEN; k++) acc += mulq(wh[k], xh[k]);
        for (int k = 0; k < PATH_LEN; k++) xf += mulq(sh[k], xh[k]);
        expected_y = sat(acc);
        fh[0] = sat(xf);
      end
      for (int k = 0; k < CTRL_LEN; k++)
        wh[k] = sat(wh[k] + mulq(longint'(280), mulq(longint'(ein), fh[k])));
      n_accepted++;
    end
  end

  always @(posedge pl_clk) begin
    if (rst_n && yvalid) begin
      if (y !== 24'(expected_y) && first_mismatch < 0) begin
        first_mismatch = n_accepted;
        $display("[%0t] FIRST MISMATCH at sample %0d: RTL y=%0d oracle expected_y=%0d",
          $time, n_accepted, $signed(y), expected_y);
      end
    end
    if (rst_n && (ao || au || dover || du))
      $fatal(1, "unexpected FIFO fault at sample %0d", n_accepted);
  end

  task automatic feed_sample(input logic signed [23:0] l, input logic signed [23:0] r);
    @(negedge busy);
    @(posedge audio_clk);
    adc_left_q23 = l; adc_right_q23 = r; adc_frame_valid = 1;
    @(posedge audio_clk);
    adc_frame_valid = 0;
  endtask

  int i;
  initial begin
    string vec_dir;
    int fd;
    if (!$value$plusargs("vectors=%s", vec_dir)) vec_dir = "matlab/matlab_out_bittrue_fixed_v2_24k";
    $readmemh({vec_dir, "/shat_final_q23_hex.txt"}, shat_init);
    fd = $fopen({vec_dir, "/x_q23_int.txt"}, "r");
    if (fd == 0) $fatal(1, "cannot open x_q23_int.txt");
    for (i = 0; i < NSAMP; i++) begin
      int v; if ($fscanf(fd, "%d\n", v) != 1) $fatal(1, "short x_q23_int.txt at %0d", i);
      xvec[i] = 24'(v);
    end
    $fclose(fd);
    fd = $fopen({vec_dir, "/d_q23_int.txt"}, "r");
    if (fd == 0) $fatal(1, "cannot open d_q23_int.txt");
    for (i = 0; i < NSAMP; i++) begin
      int v; if ($fscanf(fd, "%d\n", v) != 1) $fatal(1, "short d_q23_int.txt at %0d", i);
      dvec[i] = 24'(v);
    end
    $fclose(fd);
    for (int k = 0; k < PATH_LEN; k++) sh[k] = longint'(shat_init[k]);
    for (int k = 0; k < CTRL_LEN; k++) begin wh[k] = 0; xh[k] = 0; fh[k] = 0; end

    repeat (10) @(negedge pl_clk);
    rst_n = 1;
    // The fix under test: wait for the post-reset walking-clear (CLR_ALL)
    // to actually finish before loading shat, matching kr260_anc_tool.c's
    // corrected ordering (load shat AFTER safe_init()'s reset has settled,
    // not before it). load_shat writes issued while idle==0 are silently
    // dropped by anc_fxlms_24k_bram.sv's own "if (load_shat && idle && ...)"
    // gate -- that silent drop was the entire bug.
    wait (arb_i.core.idle);
    repeat (5) @(negedge pl_clk);

    for (int k = 0; k < PATH_LEN; k++) begin
      @(negedge pl_clk);
      load_shat = 1; shat_load_addr = k[$clog2(PATH_LEN)-1:0]; shat_load_data = shat_init[k];
    end
    @(negedge pl_clk); load_shat = 0;

    @(negedge pl_clk); enable = 1;

    for (i = 0; i < NSAMP; i++) feed_sample(xvec[i], dvec[i]);

    repeat (2000) @(posedge audio_clk);

    $display("samples fed=%0d accepted(oracle)=%0d final RTL y=%0d final oracle y=%0d dac_peak_q23=%0d",
      NSAMP, n_accepted, $signed(y), expected_y, dac_peak_q23);
    if (first_mismatch >= 0)
      $fatal(1, "RTL diverges from bit-exact oracle at sample %0d -- shat did not survive into the live session", first_mismatch);
    if (dac_peak_q23 == 0)
      $fatal(1, "dac_peak_q23 stayed exactly 0 for %0d samples -- shat did not survive into the live session", NSAMP);
    $display("LIVE_SHAT_PERSISTENCE_PASS samples=%0d", NSAMP);
    $finish;
  end

  initial begin #500ms; $fatal(1, "tb_live_shat_persistence timeout"); end
endmodule
