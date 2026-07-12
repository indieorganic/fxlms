module tb_anc_fxlms_24k;

  localparam int DW       = 24;
  localparam int PATH_LEN = 750;
  localparam int CTRL_LEN = 1050;
  localparam int NS_ID    = 36000;
  localparam int NS_ANC   = 36000;

  logic clk = 0;
  always #2.5 clk = ~clk; // 200 MHz

  logic rst_n;
  logic sample_tick;
  logic start_id, start_anc;
  logic signed [DW-1:0] probe_in, mic_in, x_in, err_in;
  logic signed [DW-1:0] y_out;
  logic y_out_valid, id_done;

  logic signed [DW-1:0] s_true [0:PATH_LEN-1];
  logic signed [DW-1:0] d_vec  [0:NS_ANC-1];
  logic signed [DW-1:0] probe_vec [0:NS_ID-1];
  logic signed [DW-1:0] zmic_vec  [0:NS_ID-1];
  logic signed [DW-1:0] x_vec     [0:NS_ANC-1];
  logic signed [DW-1:0] shat_ref  [0:PATH_LEN-1];
  logic signed [DW-1:0] w_ref     [0:CTRL_LEN-1];

  logic signed [DW-1:0] y_hist [0:PATH_LEN-1];
  integer n, k;
  logic signed [63:0] acc;
  logic signed [DW-1:0] ysec_tb;

  anc_fxlms_24k_core dut (/* connect ports */);

  task do_sample_tick;
    begin
      sample_tick = 1;
      @(posedge clk);
      sample_tick = 0;
    end
  endtask

  function automatic logic signed [DW-1:0] sat24(input logic signed [63:0] x);
    if (x > 24'sh7FFFFF) sat24 = 24'sh7FFFFF;
    else if (x < -24'sh800000) sat24 = -24'sh800000;
    else sat24 = x[DW-1:0];
  endfunction

  function automatic logic signed [DW-1:0] mul_q23(
    input logic signed [DW-1:0] a,
    input logic signed [DW-1:0] b
  );
    logic signed [63:0] p;
    begin
      p = a * b;
      mul_q23 = sat24(p >>> 23);
    end
  endfunction

  initial begin
    $readmemb("probe_q23_int.txt", probe_vec);
    $readmemb("z_mic_q23_int.txt", zmic_vec);
    $readmemb("x_q23_int.txt",     x_vec);
    $readmemb("d_q23_int.txt",     d_vec);
    $readmemb("s_true_q23_int.txt", s_true);
    $readmemb("shat_final_q23_int.txt", shat_ref);
    $readmemb("w_final_q23_int.txt",    w_ref);

    rst_n = 0;
    sample_tick = 0;
    start_id = 0;
    start_anc = 0;
    probe_in = 0;
    mic_in   = 0;
    x_in     = 0;
    err_in   = 0;
    repeat (20) @(posedge clk);
    rst_n = 1;

    // ---- ID phase
    @(posedge clk);
    start_id = 1;
    @(posedge clk);
    start_id = 0;

    for (n = 0; n < NS_ID; n++) begin
      probe_in = probe_vec[n];
      mic_in   = zmic_vec[n];
      do_sample_tick();
      wait (!dut.busy);
    end

    wait (id_done);

    for (k = 0; k < PATH_LEN; k++) begin
      dut.coef_rd_en   = 1'b1;
      dut.coef_rd_sel  = 1'b0;
      dut.coef_rd_addr = k;
      @(posedge clk);
      if ($signed(dut.coef_rd_data) !== $signed(shat_ref[k]))
        $display("SHAT mismatch k=%0d dut=%0d ref=%0d", k, dut.coef_rd_data, shat_ref[k]);
    end

    // ---- ANC phase
    @(posedge clk);
    start_anc = 1;
    @(posedge clk);
    start_anc = 0;

    for (k=0; k<PATH_LEN; k++) y_hist[k] = '0;

    for (n = 0; n < NS_ANC; n++) begin
      x_in = x_vec[n];

      // ysec_tb from previous y history
      acc = 0;
      for (k=0; k<PATH_LEN; k++) acc += mul_q23(s_true[k], y_hist[k]);
      ysec_tb = sat24(acc);

      err_in = sat24($signed(d_vec[n]) - $signed(ysec_tb));

      do_sample_tick();
      wait (!dut.busy);

      if (y_out_valid) begin
        for (k=PATH_LEN-1; k>0; k--) y_hist[k] = y_hist[k-1];
        y_hist[0] = y_out;
      end
    end

    // compare final w_ctrl
    for (k = 0; k < CTRL_LEN; k++) begin
      dut.coef_rd_en   = 1'b1;
      dut.coef_rd_sel  = 1'b1;
      dut.coef_rd_addr = k;
      @(posedge clk);
      if ($signed(dut.coef_rd_data) !== $signed(w_ref[k]))
        $display("W mismatch k=%0d dut=%0d ref=%0d", k, dut.coef_rd_data, w_ref[k]);
    end

    $finish;
  end
endmodule

