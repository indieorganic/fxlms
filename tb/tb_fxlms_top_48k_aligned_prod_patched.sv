`timescale 1ns/1ps
import fxlms_pkg::*;

module tb_fxlms_top_48k_aligned_prod_patched;
  localparam int CLK_PER_NS = 5;

  int CTRL_LEN, SHAT_LEN, S_LEN, NSAMP, PCT_TOL, ABS_TOL_LSB, PASS_MAX_FAILS;
  int EARLY_WINDOW, STEADY_START, STEADY_WINDOW, FINAL_W_ABS_TOL_LSB, FINAL_W_PCT_TOL;
  int CONV_CHECK_START, ENABLE_WAVES, ENABLE_LOG_CSV, ENABLE_STRICT_FATAL;
  int ADAPT_ENABLE, CHECK_FINAL_W, PRELOAD_SHAT, PRELOAD_S;

  string VEC_DIR, SUMMARY_CSV;

  logic clk, rst_n, sample_in_valid, sample_in_ready, sample_out_valid, adapt_enable;
  q23_t x_in, d_in, y_out, xf_out, ysec_out, e_out, mu_q23, coeff_wdata, coeff_rdata;
  logic coeff_we;
  logic [1:0] coeff_sel;
  logic [15:0] coeff_addr;
  logic [31:0] sample_count;
  logic [3:0] state_dbg;
  logic [15:0] tap_idx_dbg;
  q23_t dbg_x_cur, dbg_xf_cur, dbg_w0, dbg_w1, dbg_w2, dbg_w3;

  int x_mem[], d_mem[], y_exp_mem[], xf_exp_mem[], ysec_exp_mem[], e_exp_mem[];
  int w_exp_mem[], shat_mem_exp[], s_mem_exp[];
  integer fd_x, fd_d, fd_y, fd_xf, fd_ysec, fd_e, fd_w, fd_shat, fd_s, fd_csv, rc, i;

  integer total_mismatches, y_mismatches, xf_mismatches, ysec_mismatches, e_mismatches, w_mismatches;
  longint signed sum_abs_err_y, sum_abs_err_xf, sum_abs_err_ysec, sum_abs_err_e;
  longint signed max_abs_err_y, max_abs_err_xf, max_abs_err_ysec, max_abs_err_e;
  longint signed early_sum_abs_err_e, early_sig_sum_e, steady_sum_abs_err_e, steady_sig_sum_e;
  integer conv_pass_count, conv_fail_count;

  fxlms_top_48k_aligned_patched #(
    .SAMPLE_RATE_HZ(48000),
    .CLK_RATE_HZ(200_000_000),
    .CTRL_LEN(2100),
    .SHAT_LEN(1500),
    .S_LEN(1500)
  ) dut (
    .clk(clk), .rst_n(rst_n),
    .sample_in_valid(sample_in_valid), .sample_in_ready(sample_in_ready),
    .x_in(x_in), .d_in(d_in),
    .sample_out_valid(sample_out_valid),
    .y_out(y_out), .xf_out(xf_out), .ysec_out(ysec_out), .e_out(e_out),
    .adapt_enable(adapt_enable), .mu_q23(mu_q23),
    .coeff_we(coeff_we), .coeff_sel(coeff_sel), .coeff_addr(coeff_addr),
    .coeff_wdata(coeff_wdata), .coeff_rdata(coeff_rdata),
    .sample_count(sample_count), .state_dbg(state_dbg), .tap_idx_dbg(tap_idx_dbg),
    .dbg_x_cur(dbg_x_cur), .dbg_xf_cur(dbg_xf_cur),
    .dbg_w0(dbg_w0), .dbg_w1(dbg_w1), .dbg_w2(dbg_w2), .dbg_w3(dbg_w3)
  );

  function automatic longint signed iabs(input longint signed x);
    iabs = (x < 0) ? -x : x;
  endfunction

  function automatic longint signed tol_from_expected(input longint signed exp_val, input int pct_tol, input int abs_tol_lsb);
    longint signed mag, pct_term;
    begin
      mag = iabs(exp_val);
      pct_term = (mag * pct_tol + 99) / 100;
      tol_from_expected = (pct_term < abs_tol_lsb) ? abs_tol_lsb : pct_term;
    end
  endfunction

  function automatic real safe_db_ratio(input longint signed num_sum, input longint signed den_sum);
    real num_r, den_r;
    begin
      num_r = (num_sum <= 0) ? 1.0 : real'(num_sum);
      den_r = (den_sum <= 0) ? 1.0 : real'(den_sum);
      safe_db_ratio = 20.0 * $log10(num_r / den_r);
    end
  endfunction

  task automatic record_scalar_metric(input integer idx, input longint signed got_val, input longint signed exp_val, input string sig_name,
                                      inout integer mismatch_ctr, inout longint signed sum_abs_err, inout longint signed max_abs_err);
    longint signed err, abs_err, tol;
    begin
      err = got_val - exp_val;
      abs_err = iabs(err);
      tol = tol_from_expected(exp_val, PCT_TOL, ABS_TOL_LSB);
      sum_abs_err += abs_err;
      if (abs_err > max_abs_err) max_abs_err = abs_err;
      if (sig_name == "e_out") begin
        if (idx < EARLY_WINDOW) begin
          early_sum_abs_err_e += abs_err;
          early_sig_sum_e += iabs(exp_val);
        end
        if ((idx >= STEADY_START) && (idx < (STEADY_START + STEADY_WINDOW))) begin
          steady_sum_abs_err_e += abs_err;
          steady_sig_sum_e += iabs(exp_val);
        end
      end
      if (abs_err > tol) begin
        mismatch_ctr += 1;
        total_mismatches += 1;
        $display("ERROR %s[%0d]: got=%0d exp=%0d err=%0d tol=%0d", sig_name, idx, got_val, exp_val, abs_err, tol);
      end
    end
  endtask

  task automatic record_convergence_check(input integer idx, input longint signed got_val, input longint signed exp_val);
    longint signed tol, err;
    begin
      if (idx >= CONV_CHECK_START) begin
        err = iabs(got_val - exp_val);
        tol = tol_from_expected(exp_val, PCT_TOL, ABS_TOL_LSB);
        if (err <= tol) conv_pass_count += 1;
        else conv_fail_count += 1;
      end
    end
  endtask

  task automatic print_progress(input integer idx);
    begin
      if ((idx % 1000) == 0)
        $display("INFO sample %0d: y=%0d exp=%0d xf=%0d exp=%0d ysec=%0d exp=%0d e=%0d exp=%0d state=%0d count=%0d",
                 idx, y_out, y_exp_mem[idx], xf_out, xf_exp_mem[idx], ysec_out, ysec_exp_mem[idx], e_out, e_exp_mem[idx], state_dbg, sample_count);
    end
  endtask

  task automatic load_required_file(input string fname, output integer fd_out);
    begin
      fd_out = $fopen(fname, "r");
      if (fd_out == 0) $fatal(1, "Cannot open %s", fname);
    end
  endtask

  task automatic load_vectors;
    string fname;
    begin
      x_mem = new[NSAMP]; d_mem = new[NSAMP]; y_exp_mem = new[NSAMP]; xf_exp_mem = new[NSAMP];
      ysec_exp_mem = new[NSAMP]; e_exp_mem = new[NSAMP];
      w_exp_mem = new[CTRL_LEN]; shat_mem_exp = new[SHAT_LEN]; s_mem_exp = new[S_LEN];

      fname = {VEC_DIR, "/x_q23_int.txt"}; load_required_file(fname, fd_x);
      for (i = 0; i < NSAMP; i++) begin rc = $fscanf(fd_x, "%d\n", x_mem[i]); if (rc != 1) $fatal(1, "Failed reading %s idx=%0d", fname, i); end
      $fclose(fd_x);

      fname = {VEC_DIR, "/d_q23_int.txt"}; load_required_file(fname, fd_d);
      for (i = 0; i < NSAMP; i++) begin rc = $fscanf(fd_d, "%d\n", d_mem[i]); if (rc != 1) $fatal(1, "Failed reading %s idx=%0d", fname, i); end
      $fclose(fd_d);

      fname = {VEC_DIR, "/y_q23_int.txt"}; load_required_file(fname, fd_y);
      for (i = 0; i < NSAMP; i++) begin rc = $fscanf(fd_y, "%d\n", y_exp_mem[i]); if (rc != 1) $fatal(1, "Failed reading %s idx=%0d", fname, i); end
      $fclose(fd_y);

      fname = {VEC_DIR, "/xf_q23_int.txt"}; load_required_file(fname, fd_xf);
      for (i = 0; i < NSAMP; i++) begin rc = $fscanf(fd_xf, "%d\n", xf_exp_mem[i]); if (rc != 1) $fatal(1, "Failed reading %s idx=%0d", fname, i); end
      $fclose(fd_xf);

      fname = {VEC_DIR, "/ysec_q23_int.txt"}; load_required_file(fname, fd_ysec);
      for (i = 0; i < NSAMP; i++) begin rc = $fscanf(fd_ysec, "%d\n", ysec_exp_mem[i]); if (rc != 1) $fatal(1, "Failed reading %s idx=%0d", fname, i); end
      $fclose(fd_ysec);

      fname = {VEC_DIR, "/e_q23_int.txt"}; load_required_file(fname, fd_e);
      for (i = 0; i < NSAMP; i++) begin rc = $fscanf(fd_e, "%d\n", e_exp_mem[i]); if (rc != 1) $fatal(1, "Failed reading %s idx=%0d", fname, i); end
      $fclose(fd_e);

      fname = {VEC_DIR, "/shat_final_q23_int.txt"}; load_required_file(fname, fd_shat);
      for (i = 0; i < SHAT_LEN; i++) begin rc = $fscanf(fd_shat, "%d\n", shat_mem_exp[i]); if (rc != 1) $fatal(1, "Failed reading %s idx=%0d", fname, i); end
      $fclose(fd_shat);

      fname = {VEC_DIR, "/s_true_q23_int.txt"};
      fd_s = $fopen(fname, "r");
      if (fd_s != 0) begin
        PRELOAD_S = 1;
        for (i = 0; i < S_LEN; i++) begin rc = $fscanf(fd_s, "%d\n", s_mem_exp[i]); if (rc != 1) $fatal(1, "Failed reading %s idx=%0d", fname, i); end
        $fclose(fd_s);
      end else begin
        PRELOAD_S = 0;
        $display("WARNING optional file not found: %s", fname);
      end

      fname = {VEC_DIR, "/w_final_q23_int.txt"};
      fd_w = $fopen(fname, "r");
      if (fd_w != 0) begin
        CHECK_FINAL_W = 1;
        for (i = 0; i < CTRL_LEN; i++) begin rc = $fscanf(fd_w, "%d\n", w_exp_mem[i]); if (rc != 1) $fatal(1, "Failed reading %s idx=%0d", fname, i); end
        $fclose(fd_w);
      end else begin
        CHECK_FINAL_W = 0;
      end
    end
  endtask

  task automatic preload_coeffs(input [1:0] sel, input int ntaps, input int vals[]);
    begin
      for (i = 0; i < ntaps; i++) begin
        @(posedge clk);
        coeff_we    <= 1'b1;
        coeff_sel   <= sel;
        coeff_addr  <= i[15:0];
        coeff_wdata <= q23_t'(vals[i]);
      end
      @(posedge clk);
      coeff_we <= 1'b0;
      coeff_sel <= '0;
      coeff_addr <= '0;
      coeff_wdata <= '0;
    end
  endtask

  initial begin clk = 1'b0; forever #(CLK_PER_NS/2) clk = ~clk; end

  initial begin
    CTRL_LEN = 2100; SHAT_LEN = 1500; S_LEN = 1500; NSAMP = 72000;
    PCT_TOL = 5; ABS_TOL_LSB = 64; PASS_MAX_FAILS = 12000;
    EARLY_WINDOW = 4000; STEADY_START = 68000; STEADY_WINDOW = 4000;
    FINAL_W_ABS_TOL_LSB = 64; FINAL_W_PCT_TOL = 5; CONV_CHECK_START = 68000;
    ENABLE_WAVES = 1; ENABLE_LOG_CSV = 1; ENABLE_STRICT_FATAL = 1;
    ADAPT_ENABLE = 1; CHECK_FINAL_W = 0; PRELOAD_SHAT = 1; PRELOAD_S = 1;
    VEC_DIR = "."; SUMMARY_CSV = "tb_fxlms_top_48k_summary.csv";

    void'($value$plusargs("CTRL_LEN=%d", CTRL_LEN));
    void'($value$plusargs("SHAT_LEN=%d", SHAT_LEN));
    void'($value$plusargs("S_LEN=%d", S_LEN));
    void'($value$plusargs("NSAMP=%d", NSAMP));
    void'($value$plusargs("PCT_TOL=%d", PCT_TOL));
    void'($value$plusargs("ABS_TOL_LSB=%d", ABS_TOL_LSB));
    void'($value$plusargs("PASS_MAX_FAILS=%d", PASS_MAX_FAILS));
    void'($value$plusargs("ADAPT_ENABLE=%d", ADAPT_ENABLE));
    void'($value$plusargs("PRELOAD_SHAT=%d", PRELOAD_SHAT));
    void'($value$plusargs("PRELOAD_S=%d", PRELOAD_S));
    void'($value$plusargs("VEC_DIR=%s", VEC_DIR));
    void'($value$plusargs("SUMMARY_CSV=%s", SUMMARY_CSV));

    $display("TB CONFIG 48k patched: VEC_DIR=%s NSAMP=%0d CTRL_LEN=%0d SHAT_LEN=%0d S_LEN=%0d", VEC_DIR, NSAMP, CTRL_LEN, SHAT_LEN, S_LEN);
  end

  initial begin
    if (ENABLE_WAVES) begin
  //    $shm_open("waves_top_48k_patched.shm");
  //    $shm_probe("AS");
        $fsdbDumpfile("test_48k.fsdb");
        $fsdbDumpvars;
    end
  end

  initial begin
    total_mismatches = 0; y_mismatches = 0; xf_mismatches = 0; ysec_mismatches = 0; e_mismatches = 0; w_mismatches = 0;
    sum_abs_err_y = 0; sum_abs_err_xf = 0; sum_abs_err_ysec = 0; sum_abs_err_e = 0;
    max_abs_err_y = 0; max_abs_err_xf = 0; max_abs_err_ysec = 0; max_abs_err_e = 0;
    early_sum_abs_err_e = 0; early_sig_sum_e = 0; steady_sum_abs_err_e = 0; steady_sig_sum_e = 0;
    conv_pass_count = 0; conv_fail_count = 0;

    rst_n = 1'b0; sample_in_valid = 1'b0; x_in = '0; d_in = '0;
    adapt_enable = ADAPT_ENABLE; mu_q23 = 24'sd140;
    coeff_we = 1'b0; coeff_sel = '0; coeff_addr = '0; coeff_wdata = '0;

    load_vectors();

    if (ENABLE_LOG_CSV) begin
      fd_csv = $fopen(SUMMARY_CSV, "w");
      if (fd_csv != 0) $fwrite(fd_csv, "idx,got_y,exp_y,err_y,got_xf,exp_xf,err_xf,got_ysec,exp_ysec,err_ysec,got_e,exp_e,err_e\n");
    end else fd_csv = 0;

    repeat (20) @(posedge clk);
    rst_n <= 1'b1;
    repeat (10) @(posedge clk);

    if (PRELOAD_SHAT) begin
      $display("INFO preloading SHAT coefficients...");
      preload_coeffs(2'd1, SHAT_LEN, shat_mem_exp);
    end
    if (PRELOAD_S) begin
      $display("INFO preloading true S coefficients...");
      preload_coeffs(2'd2, S_LEN, s_mem_exp);
    end
    repeat (10) @(posedge clk);

    for (i = 0; i < NSAMP; i++) begin
      @(posedge clk iff sample_in_ready);
      sample_in_valid <= 1'b1;
      x_in <= q23_t'(x_mem[i]);
      d_in <= q23_t'(d_mem[i]);

      @(posedge clk);
      sample_in_valid <= 1'b0;

      @(posedge clk iff sample_out_valid);
      #1;

      print_progress(i);
      record_scalar_metric(i, $signed(y_out), y_exp_mem[i], "y_out", y_mismatches, sum_abs_err_y, max_abs_err_y);
      record_scalar_metric(i, $signed(xf_out), xf_exp_mem[i], "xf_out", xf_mismatches, sum_abs_err_xf, max_abs_err_xf);
      record_scalar_metric(i, $signed(ysec_out), ysec_exp_mem[i], "ysec_out", ysec_mismatches, sum_abs_err_ysec, max_abs_err_ysec);
      record_scalar_metric(i, $signed(e_out), e_exp_mem[i], "e_out", e_mismatches, sum_abs_err_e, max_abs_err_e);
      record_convergence_check(i, $signed(e_out), e_exp_mem[i]);

      if (ENABLE_LOG_CSV && (fd_csv != 0))
        $fwrite(fd_csv, "%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d\n",
                i, $signed(y_out), y_exp_mem[i], iabs($signed(y_out)-y_exp_mem[i]),
                $signed(xf_out), xf_exp_mem[i], iabs($signed(xf_out)-xf_exp_mem[i]),
                $signed(ysec_out), ysec_exp_mem[i], iabs($signed(ysec_out)-ysec_exp_mem[i]),
                $signed(e_out), e_exp_mem[i], iabs($signed(e_out)-e_exp_mem[i]));
    end

    if (CHECK_FINAL_W) begin
      for (i = 0; i < CTRL_LEN; i++) begin
        longint signed got_v, exp_v, err_v, tol_v;
        got_v = dut.w_mem[i];
        exp_v = w_exp_mem[i];
        err_v = iabs(got_v - exp_v);
        tol_v = tol_from_expected(exp_v, FINAL_W_PCT_TOL, FINAL_W_ABS_TOL_LSB);
        if (err_v > tol_v) begin
          w_mismatches += 1;
          total_mismatches += 1;
          $display("ERROR w_final[%0d]: got=%0d exp=%0d err=%0d tol=%0d", i, got_v, exp_v, err_v, tol_v);
        end
      end
    end

    $display("------------------------------------------------------------");
    $display("SUMMARY: fxlms_top_48k_aligned patched production verification");
    $display("  y mismatches              = %0d", y_mismatches);
    $display("  xf mismatches             = %0d", xf_mismatches);
    $display("  ysec mismatches           = %0d", ysec_mismatches);
    $display("  e mismatches              = %0d", e_mismatches);
    $display("  final w mismatches        = %0d", w_mismatches);
    $display("  total mismatches          = %0d", total_mismatches);
    $display("  mean abs err y            = %.3f LSB", (NSAMP > 0) ? real'(sum_abs_err_y)/real'(NSAMP) : 0.0);
    $display("  mean abs err xf           = %.3f LSB", (NSAMP > 0) ? real'(sum_abs_err_xf)/real'(NSAMP) : 0.0);
    $display("  mean abs err ysec         = %.3f LSB", (NSAMP > 0) ? real'(sum_abs_err_ysec)/real'(NSAMP) : 0.0);
    $display("  mean abs err e            = %.3f LSB", (NSAMP > 0) ? real'(sum_abs_err_e)/real'(NSAMP) : 0.0);
    $display("  max abs err y             = %0d LSB", max_abs_err_y);
    $display("  max abs err xf            = %0d LSB", max_abs_err_xf);
    $display("  max abs err ysec          = %0d LSB", max_abs_err_ysec);
    $display("  max abs err e             = %0d LSB", max_abs_err_e);
    $display("  early abs-err / signal e  = %.3f dB", safe_db_ratio(early_sum_abs_err_e, early_sig_sum_e));
    $display("  steady abs-err / signal e = %.3f dB", safe_db_ratio(steady_sum_abs_err_e, steady_sig_sum_e));
    $display("  convergence pass count    = %0d", conv_pass_count);
    $display("  convergence fail count    = %0d", conv_fail_count);
    if ((conv_pass_count + conv_fail_count) > 0)
      $display("  convergence pass ratio    = %.3f", real'(conv_pass_count) / real'(conv_pass_count + conv_fail_count));
    $display("------------------------------------------------------------");

    if (fd_csv != 0) $fclose(fd_csv);

    if (total_mismatches > PASS_MAX_FAILS) begin
      $display("FAIL: fxlms_top_48k_aligned had %0d mismatches (limit=%0d).", total_mismatches, PASS_MAX_FAILS);
      if (ENABLE_STRICT_FATAL) $fatal(1, "FxLMS 48k top-level patched production verification failed");
      else $finish;
    end else begin
      $display("PASS: fxlms_top_48k_aligned passed with %0d mismatches (limit=%0d).", total_mismatches, PASS_MAX_FAILS);
      $finish;
    end
  end
endmodule
