`timescale 1ns/1ps
// Full Phase 4 chain in simulation: axil_phase4_bridge + fxlms_closed_loop_stream
// + fxlms_core_arbiter + anc_fxlms_24k_bram, driven directly (no AXI4-Lite
// layer) with the real 48000-sample MATLAB reference vectors. Isolates
// whether the divergence seen on real hardware (first ~810 samples exact,
// then diverging) is a genuine RTL/wiring bug (would reproduce here) or a
// real-hardware-specific issue (would NOT reproduce here, since
// secondary_path_fir.sv alone was already proven bit-exact against the
// same vectors in tb_secondary_path_fir_ref.sv).
module tb_phase4_integration;
  localparam int DW = 24, PATH_LEN = 750, CTRL_LEN = 1050, S_LEN = 750;
  localparam int AW = $clog2(S_LEN);
  localparam int NSAMP = 48000;

  logic clk = 0, rst_n = 0;
  always #5 clk = ~clk;

  // Register-level stimulus (mirrors what kr260_axil_regs.sv would drive).
  logic signed [DW-1:0] p4_x_in, p4_d_in;
  logic p4_sample_commit;
  logic signed [DW-1:0] p4_y_out, p4_e_out;
  logic [31:0] p4_result_count;

  logic dplant_coef_load;
  logic [AW-1:0] dplant_coef_load_addr;
  logic signed [DW-1:0] dplant_coef_load_data;

  logic load_shat;
  logic [9:0] shat_load_addr;
  logic signed [23:0] shat_load_data;
  logic [9:0] shat_read_addr;
  logic signed [23:0] shat_read_data;

  // Regression copy (2026-11-21): hold mode 3 through reset CLR_ALL and the
  // shat/plant loads, then select Phase 4, as the board tool does. Since the
  // 2026-10-05 drain fix the arbiter owns the core as mode 3 during the reset
  // clear, so a start_anc raised at t=0 by an already-enabled Phase 4 stream is
  // dropped and the original bench waits forever on result_count.
  logic [1:0] mode = 2'd3;
  logic core_idle;

  wire p4_sample_tick_w, p4_start_anc_w;
  wire signed [23:0] p4_x_in_w, p4_err_in_w;
  wire p4_err_valid_w;
  wire signed [23:0] core_x_in, core_err_in; // unused (Phase 5 bundle)
  wire core_err_valid;
  wire core_sample_tick, core_start_anc, core_start_id;
  wire signed [23:0] core_probe_in, core_mic_in;
  wire core_id_done;
  wire signed [23:0] core_y_out;
  wire core_y_valid;

  fxlms_core_arbiter #(.DW(24), .PATH_LEN(PATH_LEN), .CTRL_LEN(CTRL_LEN)) core_arb_i (
    .clk(clk), .rst_n(rst_n), .mode(mode),
    .load_shat(load_shat), .shat_load_addr(shat_load_addr), .shat_load_data(shat_load_data),
    .p3_sample_tick(1'b0), .p4_sample_tick(p4_sample_tick_w), .p5_sample_tick(core_sample_tick),
    .p3_start_anc(1'b0), .p4_start_anc(p4_start_anc_w), .p5_start_anc(core_start_anc),
    .p3_x_in('0), .p4_x_in(p4_x_in_w), .p5_x_in(core_x_in),
    .p3_err_in('0), .p4_err_in(p4_err_in_w), .p5_err_in(core_err_in),
    .p3_err_valid(1'b1), .p4_err_valid(p4_err_valid_w), .p5_err_valid(core_err_valid),
    .p5_start_id(core_start_id), .p5_probe_in(core_probe_in), .p5_mic_in(core_mic_in),
    .shat_read_addr(shat_read_addr), .shat_read_data(shat_read_data), .id_done(core_id_done),
    .idle(core_idle), .y_out(core_y_out), .y_valid(core_y_valid)
  );

  wire [63:0] p4_s_tdata, p4_m_tdata;
  wire p4_s_tvalid, p4_s_tready, p4_m_tvalid, p4_m_tready;

  fxlms_closed_loop_stream #(.DW(24), .PATH_LEN(PATH_LEN), .CTRL_LEN(CTRL_LEN), .S_LEN(S_LEN)) phase4_i (
    .clk(clk), .rst_n(rst_n), .enable(mode == 2'd1),
    .s_tdata(p4_s_tdata), .s_tkeep(8'hFF), .s_tlast(1'b1),
    .s_tvalid(p4_s_tvalid), .s_tready(p4_s_tready),
    .m_tdata(p4_m_tdata), .m_tkeep(), .m_tlast(), .m_tvalid(p4_m_tvalid), .m_tready(p4_m_tready),
    .busy(), .sample_valid(),
    .dplant_coef_load(dplant_coef_load), .dplant_coef_load_addr(dplant_coef_load_addr),
    .dplant_coef_load_data(dplant_coef_load_data),
    .core_sample_tick(p4_sample_tick_w), .core_start_anc(p4_start_anc_w),
    .core_x_in(p4_x_in_w), .core_err_in(p4_err_in_w), .core_err_valid(p4_err_valid_w),
    .core_idle(core_idle), .core_y_out(core_y_out), .core_y_valid(core_y_valid)
  );

  axil_phase4_bridge #(.DW(24)) bridge_i (
    .clk(clk), .rst_n(rst_n),
    .x_in(p4_x_in), .d_in(p4_d_in), .sample_commit(p4_sample_commit),
    .y_out(p4_y_out), .e_out(p4_e_out), .result_count(p4_result_count),
    .s_tdata(p4_s_tdata), .s_tvalid(p4_s_tvalid), .s_tready(p4_s_tready),
    .m_tdata(p4_m_tdata), .m_tvalid(p4_m_tvalid), .m_tready(p4_m_tready)
  );

  int shat [0:PATH_LEN-1];
  int s_test [0:S_LEN-1];
  int x_ref [0:NSAMP-1], d_ref [0:NSAMP-1], y_ref [0:NSAMP-1], e_ref [0:NSAMP-1];
  int fd, code, val;

  initial begin
    fd = $fopen("/data/fxlms/matlab/matlab_out_bittrue_fixed_v2_24k/shat_final_q23_hex.txt", "r");
    for (int i = 0; i < PATH_LEN; i++) begin code = $fscanf(fd, "%h\n", val); shat[i] = val; end
    $fclose(fd);
    fd = $fopen("/data/fxlms/matlab/matlab_out_bittrue_fixed_v2_24k/s_true_q23_int.txt", "r");
    for (int i = 0; i < S_LEN; i++) begin code = $fscanf(fd, "%d\n", val); s_test[i] = val; end
    $fclose(fd);
    fd = $fopen("/data/fxlms/matlab/matlab_out_bittrue_fixed_v2_24k/x_q23_int.txt", "r");
    for (int i = 0; i < NSAMP; i++) begin code = $fscanf(fd, "%d\n", val); x_ref[i] = val; end
    $fclose(fd);
    fd = $fopen("/data/fxlms/matlab/matlab_out_bittrue_fixed_v2_24k/d_q23_int.txt", "r");
    for (int i = 0; i < NSAMP; i++) begin code = $fscanf(fd, "%d\n", val); d_ref[i] = val; end
    $fclose(fd);
    fd = $fopen("/data/fxlms/matlab/matlab_out_bittrue_fixed_v2_24k/y_q23_int.txt", "r");
    for (int i = 0; i < NSAMP; i++) begin code = $fscanf(fd, "%d\n", val); y_ref[i] = val; end
    $fclose(fd);
    fd = $fopen("/data/fxlms/matlab/matlab_out_bittrue_fixed_v2_24k/e_q23_int.txt", "r");
    for (int i = 0; i < NSAMP; i++) begin code = $fscanf(fd, "%d\n", val); e_ref[i] = val; end
    $fclose(fd);

    p4_x_in = 0; p4_d_in = 0; p4_sample_commit = 0;
    load_shat = 0; shat_load_addr = 0; shat_load_data = 0; shat_read_addr = 0;
    dplant_coef_load = 0; dplant_coef_load_addr = 0; dplant_coef_load_data = 0;

    repeat (4) @(posedge clk);
    rst_n = 1'b1;

    while (!core_idle) @(posedge clk);

    // Load shat.
    for (int i = 0; i < PATH_LEN; i++) begin
      load_shat = 1'b1; shat_load_addr = i[9:0]; shat_load_data = shat[i];
      @(posedge clk);
    end
    load_shat = 1'b0;
    @(posedge clk);

    // Load s_test (digital plant).
    for (int i = 0; i < S_LEN; i++) begin
      dplant_coef_load = 1'b1; dplant_coef_load_addr = i[AW-1:0]; dplant_coef_load_data = s_test[i];
      @(posedge clk);
    end
    dplant_coef_load = 1'b0;
    @(posedge clk);
    mode = 2'd1;
    @(posedge clk);
    while (!core_idle || !p4_s_tready) @(posedge clk);

    begin
      int y_mismatch = 0, e_mismatch = 0, first_mismatch = -1;
      logic [31:0] last_count;
      last_count = p4_result_count;
      for (int i = 0; i < NSAMP; i++) begin
        p4_x_in = x_ref[i]; p4_d_in = d_ref[i];
        p4_sample_commit = 1'b1;
        @(posedge clk);
        p4_sample_commit = 1'b0;
        while (p4_result_count == last_count) @(posedge clk);
        last_count = p4_result_count;
        if (p4_y_out !== y_ref[i][23:0]) begin
          y_mismatch++;
          if (first_mismatch < 0) first_mismatch = i;
          if (y_mismatch <= 10) $display("Y MISMATCH i=%0d got=%0d expect=%0d", i, $signed(p4_y_out), y_ref[i]);
        end
        if (p4_e_out !== e_ref[i][23:0]) begin
          e_mismatch++;
          if (e_mismatch <= 10) $display("E MISMATCH i=%0d got=%0d expect=%0d", i, $signed(p4_e_out), e_ref[i]);
        end
      end
      $display("Y_COMPARE total=%0d mismatches=%0d", NSAMP, y_mismatch);
      $display("E_COMPARE total=%0d mismatches=%0d", NSAMP, e_mismatch);
      $display("first_mismatch=%0d", first_mismatch);
      if (y_mismatch == 0 && e_mismatch == 0) $display("PHASE4_INTEGRATION_PASS");
      else $display("PHASE4_INTEGRATION_FAIL");
    end
    $finish;
  end
endmodule
