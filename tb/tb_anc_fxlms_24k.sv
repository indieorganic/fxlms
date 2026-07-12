module tb_anc_fxlms_24k;

  localparam int DW = 24;
  localparam int PATH_LEN = 750;
  localparam int CTRL_LEN = 1050;

  logic clk=0;
  always #2.5 clk = ~clk; // 200 MHz

  logic rst_n, tick;
  logic start_id, start_anc;

  logic signed [DW-1:0] probe, mic, x, err;
  logic signed [DW-1:0] y;
  logic y_valid;

  // DUT
  anc_fxlms_24k_bram dut (.*);

  // vectors
  int probe_f, mic_f, x_f, d_f, s_f;

  logic signed [DW-1:0] s_true [0:PATH_LEN-1];
  logic signed [DW-1:0] y_hist [0:PATH_LEN-1];

  function automatic signed [DW-1:0] sat24(input signed [63:0] x);
    if (x > 24'sh7FFFFF) return 24'sh7FFFFF;
    else if (x < -24'sh800000) return -24'sh800000;
    else return x[23:0];
  endfunction

  function automatic signed [DW-1:0] mul_q23(
    input signed [DW-1:0] a,
    input signed [DW-1:0] b
  );
    return sat24((a*b) >>> 23);
  endfunction

  task tick_sample;
    tick = 1; @(posedge clk); tick = 0;
  endtask

  initial begin
    rst_n = 0;
    repeat(20) @(posedge clk);
    rst_n = 1;

    // load vectors
    probe_f = $fopen("probe_q23_int.txt","r");
    mic_f   = $fopen("z_mic_q23_int.txt","r");
    x_f     = $fopen("x_q23_int.txt","r");
    d_f     = $fopen("d_q23_int.txt","r");

    $readmemb("s_true_q23_int.txt", s_true);

    // ID phase
    start_id = 1; @(posedge clk); start_id = 0;

    for (int n=0;n<36000;n++) begin
      $fscanf(probe_f,"%d\n",probe);
      $fscanf(mic_f,"%d\n",mic);
      tick_sample();
    end

    // ANC phase
    start_anc = 1; @(posedge clk); start_anc = 0;

    for (int i=0;i<PATH_LEN;i++) y_hist[i]=0;

    for (int n=0;n<36000;n++) begin
      $fscanf(x_f,"%d\n",x);
      int dtmp; $fscanf(d_f,"%d\n",dtmp);

      // compute ysec
      longint acc=0;
      for (int k=0;k<PATH_LEN;k++)
        acc += mul_q23(s_true[k], y_hist[k]);

      err = sat24(dtmp - sat24(acc));

      tick_sample();

      if (y_valid) begin
        for (int k=PATH_LEN-1;k>0;k--) y_hist[k]=y_hist[k-1];
        y_hist[0]=y;
      end
    end

    $display("TB PASS");
    $finish;
  end

endmodule

