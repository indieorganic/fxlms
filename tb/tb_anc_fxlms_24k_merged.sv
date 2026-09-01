`timescale 1ns/1ps

module tb_anc_fxlms_24k_merged_v4;

  localparam int DW       = 24;
  localparam int Q        = 23;
  localparam int PATH_LEN = 750;
  localparam int CTRL_LEN = 1050;
  localparam int NS_ID    = 48000;
  localparam int NS_ANC   = 48000;

  logic clk = 0;
  always #10 clk = ~clk; // 50 MHz
  longint tb_cycle_count = 0;
  always @(posedge clk) tb_cycle_count++;

  logic rst_n;
  logic sample_tick;
  logic start_id, start_anc;

  logic load_shat;
  logic [$clog2(PATH_LEN)-1:0] shat_load_addr;
  logic signed [DW-1:0] shat_load_data;
  logic                  id_done;
  logic                  anc_active;
  logic signed [DW-1:0]  probe_in, mic_in;
  logic signed [DW-1:0]  x_in, err_in;
  logic signed [DW-1:0]  y_out;
  logic                  y_valid;

  anc_fxlms_24k_bram dut (
    .clk        (clk),
    .rst_n      (rst_n),
    .sample_tick(sample_tick),
    .start_id   (start_id),
    .start_anc  (start_anc),
    .load_shat  (load_shat),
    .shat_load_addr(shat_load_addr),
    .shat_load_data(shat_load_data),
    .id_done    (id_done),
    .anc_active (anc_active),
    .probe_in   (probe_in),
    .mic_in     (mic_in),
    .x_in       (x_in),
    .err_in     (err_in),
    .err_valid  (1'b1),
    .y_out      (y_out),
    .y_valid    (y_valid)
//    .coef_rd_en (1'b0)
  );

  // ------------------------------------------------------------
  // Reference vectors / plant
  // ------------------------------------------------------------
  integer probe_mem [0:NS_ID-1];
  integer mic_mem   [0:NS_ID-1];
  integer x_mem     [0:NS_ANC-1];
  integer d_mem     [0:NS_ANC-1];
  integer e_mem     [0:NS_ANC-1];
  integer s_true_mem [0:PATH_LEN-1];

  logic signed [DW-1:0] probe_vec [0:NS_ID-1];
  logic signed [DW-1:0] mic_vec   [0:NS_ID-1];
  logic signed [DW-1:0] x_vec     [0:NS_ANC-1];
  logic signed [DW-1:0] d_vec     [0:NS_ANC-1];
  logic signed [DW-1:0] e_vec     [0:NS_ANC-1];
  logic signed [DW-1:0] s_true    [0:PATH_LEN-1];
  logic signed [DW-1:0] y_hist    [0:PATH_LEN-1];

  integer n, k;
  longint signed acc64;
  logic signed [DW-1:0] ysec_tb;

  integer fd_y_rtl;
  integer fd_err_rtl;
  integer fd_dbg_rtl;
  integer fd_y_mat;
  integer fd_err_mat;
  integer fd_status;
  integer fd_shat_rtl;

  string dump_dir = "rtl_dump";
  string vec_dir  = "matlab_out_bittrue_fixed_v2_24k";

  int sample_idx;
  int y_cmp_total, y_cmp_mismatch, e_cmp_total, e_cmp_mismatch;
  longint signed y_abs_sum, e_abs_sum;
  int y_max_abs_err, e_max_abs_err;
  int anc_sample_cycles, anc_y_cycles;
  int anc_min_cycles, anc_max_cycles, anc_min_y_cycles, anc_max_y_cycles;
  longint anc_cycle_sum, anc_y_cycle_sum;
  longint anc_start_cycle;

  //function automatic logic signed [DW-1:0] sat24(input longint signed x);
  //  begin
  //    if (x > 24'sh7FFFFF)       sat24 = 24'sh7FFFFF;
  //    else if (x < -24'sh800000) sat24 = -24'sh800000;
  //    else                       sat24 = x[DW-1:0];
  //  end
  //endfunction

  parameter int SAMPLE_W = 24;
  parameter int FRAC_W   = 23;
  typedef logic signed [SAMPLE_W-1:0] q23_t;

  function automatic q23_t sat24(input logic signed [63:0] x);
    logic signed [63:0] maxv, minv;
    begin
      maxv = 64'sd8388607;
      minv = -64'sd8388608;
      if (x > maxv)      sat24 = q23_t'(maxv[23:0]);
      else if (x < minv) sat24 = q23_t'(minv[23:0]);
      else               sat24 = q23_t'(x[23:0]);
    end
  endfunction


  function automatic logic signed [DW-1:0] mul_q23(
    input logic signed [DW-1:0] a,
    input logic signed [DW-1:0] b
  );
    longint signed p;
    begin
      p = a * b;
      mul_q23 = sat24(p >>> Q);
    end
  endfunction

  task automatic do_sample_tick;
    begin
      sample_tick = 1'b1;
      @(posedge clk);
      sample_tick = 1'b0;
    end
  endtask

  task automatic open_dump_files;
    input string out_dir;
    string fn;
    begin
      fn = {out_dir, "/y_rtl_q23.txt"};
      fd_y_rtl = $fopen(fn, "w");
      if (fd_y_rtl == 0) begin
        $display("ERROR: cannot open %s", fn);
        $finish;
      end

      fn = {out_dir, "/err_rtl_q23.txt"};
      fd_err_rtl = $fopen(fn, "w");
      if (fd_err_rtl == 0) begin
        $display("ERROR: cannot open %s", fn);
        $finish;
      end

      fn = {out_dir, "/shat_rtl_q23.txt"};
      fd_shat_rtl = $fopen(fn, "w");
      if (fd_shat_rtl == 0) begin
        $display("ERROR: cannot open %s", fn);
        $finish;
      end


      fn = {out_dir, "/dbg_rtl.csv"};
      fd_dbg_rtl = $fopen(fn, "w");
      if (fd_dbg_rtl == 0) begin
        $display("ERROR: cannot open %s", fn);
        $finish;
      end

      $fwrite(fd_dbg_rtl,
        "sample_idx,mode,probe,mic,x,err_in,y_out,y_valid,id_done,anc_active\n");

      fn = {out_dir, "/tb_status.log"};
      fd_status = $fopen(fn, "w");
      if (fd_status == 0) begin
        $display("ERROR: cannot open %s", fn);
        $finish;
      end

      $display("Opened dump files under %s", out_dir);
      $fwrite(fd_status, "Opened dump files under %s\n", out_dir);
    end
  endtask

  task automatic open_matlab_reference_files;
    input string in_dir;
    string fn;
    begin
      fn = {in_dir, "/y_q23_int.txt"};
      fd_y_mat = $fopen(fn, "r");
      if (fd_y_mat == 0)
        $display("WARNING: matlab reference %s not found; y compare disabled", fn);

      fn = {in_dir, "/e_q23_int.txt"};
      fd_err_mat = $fopen(fn, "r");
      if (fd_err_mat == 0)
        $display("WARNING: matlab reference %s not found; e compare disabled", fn);
    end
  endtask

  task automatic close_dump_files;
    begin
      if (fd_y_rtl)   $fclose(fd_y_rtl);
      if (fd_err_rtl) $fclose(fd_err_rtl);
      if (fd_dbg_rtl) $fclose(fd_dbg_rtl);
      if (fd_y_mat)   $fclose(fd_y_mat);
      if (fd_err_mat) $fclose(fd_err_mat);
      if (fd_status)  $fclose(fd_status);
      if (fd_shat_rtl) $fclose(fd_shat_rtl);
    end
  endtask

  task automatic reopen_rtl_compare_files;
    input string out_dir;
    string fn;
    begin
      if (fd_y_rtl) begin
        $fclose(fd_y_rtl);
        fd_y_rtl = 0;
      end

      if (fd_err_rtl) begin
        $fclose(fd_err_rtl);
        fd_err_rtl = 0;
      end

      fn = {out_dir, "/y_rtl_q23.txt"};
      fd_y_rtl = $fopen(fn, "r");
      if (fd_y_rtl == 0) begin
        $display("ERROR: cannot reopen %s for compare", fn);
        $finish;
      end

      fn = {out_dir, "/err_rtl_q23.txt"};
      fd_err_rtl = $fopen(fn, "r");
      if (fd_err_rtl == 0) begin
        $display("ERROR: cannot reopen %s for compare", fn);
        $finish;
      end
    end
  endtask

  task automatic dump_rtl_sample;
    input int sample_idx_i;
    input int mode_i;
    input logic signed [DW-1:0] probe_i;
    input logic signed [DW-1:0] mic_i;
    input logic signed [DW-1:0] x_i;
    input logic signed [DW-1:0] err_i;
    input logic signed [DW-1:0] y_i;
    input logic y_valid_i;
    input logic id_done_i;
    input logic anc_active_i;
    begin
      if (fd_dbg_rtl) begin
        $fwrite(fd_dbg_rtl, "%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d\n",
                sample_idx_i, mode_i, probe_i, mic_i, x_i, err_i, y_i,
                y_valid_i, id_done_i, anc_active_i);
      end
      
      if (fd_y_rtl)
        $fwrite(fd_y_rtl, "%0d\n", y_i);
        
      if (fd_err_rtl) 
        $fwrite(fd_err_rtl, "%0d\n", err_i);
    end
  endtask

  task automatic compare_stream_file;
    input string name;
    input integer fd_ref;
    input integer fd_dump;
    input int max_print;
    output int total_count;
    output int mismatch_count;
    output longint signed abs_err_sum;
    output int max_abs_err;
    int ref_val, dut_val;
    int rc_ref, rc_dut;
    int idx_local, abs_err;
    begin
      total_count    = 0;
      mismatch_count = 0;
      abs_err_sum    = 0;
      max_abs_err    = 0;
      idx_local      = 0;

      if (fd_ref == 0 || fd_dump == 0) begin
        $display("INFO: compare_stream_file(%s) skipped because file handle is zero", name);
        disable compare_stream_file;
      end

      $rewind(fd_ref);
      $rewind(fd_dump);

      while (1) begin
        rc_ref = $fscanf(fd_ref, "%d\n", ref_val);
        rc_dut = $fscanf(fd_dump, "%d\n", dut_val);

        if (rc_ref != 1 || rc_dut != 1) begin
          if (rc_ref != rc_dut)
            $display("WARNING: stream length mismatch for %s at idx=%0d", name, idx_local);
          break;
        end

        abs_err = (dut_val >= ref_val) ? (dut_val - ref_val) : (ref_val - dut_val);
        total_count = total_count + 1;
        abs_err_sum = abs_err_sum + abs_err;
        if (abs_err > max_abs_err) max_abs_err = abs_err;

        if (dut_val !== ref_val) begin
          mismatch_count = mismatch_count + 1;
          if (mismatch_count <= max_print) begin
            $display("MISMATCH %s idx=%0d dut=%0d ref=%0d abs_err=%0d",
                     name, idx_local, dut_val, ref_val, abs_err);
          end
        end
        idx_local = idx_local + 1;
      end

      $display("COMPARE %-8s total=%0d mismatches=%0d mean_abs_err=%.3f max_abs_err=%0d",
               name, total_count, mismatch_count,
               (total_count > 0) ? (1.0 * abs_err_sum / total_count) : 0.0,
               max_abs_err);
    end
  endtask

  task automatic read_1d_file(input [8*256-1:0] path, input int count, inout integer mem[]);
    integer f, j, rc;
    begin
      f = $fopen(path, "r");
      if (f == 0) begin
        $display("ERROR: cannot open %0s", path);
        $finish;
      end
      for (j = 0; j < count; j = j + 1) begin
        rc = $fscanf(f, "%d\n", mem[j]);
        if (rc != 1) begin
          $display("ERROR: bad file %0s at line %0d", path, j);
          $finish;
        end
      end
      $fclose(f);
    end
  endtask

  task automatic int_mem_to_logic24_ID(
    input int count,
    input integer mem[0:NS_ID-1],
    output logic signed [DW-1:0] vec[0:NS_ID-1]
  );
    integer j;
    begin
      for (j = 0; j < count; j = j + 1) begin
        //vec[j] = sat24(mem[j]);
        vec[j] = mem[j];
        if (j<8) $display("j=%d, mem=%d, vec=%h", j, mem[j], vec[j]);
      end
    end
  endtask

  task automatic int_mem_to_logic24_ANC(
    input int count,
    input integer mem[0:NS_ANC-1],
    output logic signed [DW-1:0] vec[0:NS_ANC-1]
  );
    integer j;
    begin
      for (j = 0; j < count; j = j + 1) begin
        //vec[j] = sat24(mem[j]);
        vec[j] = mem[j];
        if (j<8) $display("j=%d, mem=%d, vec=%h", j, mem[j], vec[j]);
      end
    end
  endtask
  
   task automatic int_mem_to_logic24_LEN(
    input int count,
    input integer mem[0:PATH_LEN-1],
    output logic signed [DW-1:0] vec[0:PATH_LEN-1]
  );
    integer j;
    begin
      for (j = 0; j < count; j = j + 1) begin
        //vec[j] = sat24(mem[j]);
        vec[j] = mem[j];
        if (j<8) $display("j=%d, mem=%d, vec=%h", j, mem[j], vec[j]);
      end
    end
  endtask
   
  reg [23:0] shat_init [0:749];
  integer i;

  initial begin
    rst_n       = 1'b0;
    sample_tick = 1'b0;
    start_id    = 1'b0;
    start_anc   = 1'b0;
    load_shat   = 1'b0;
    shat_load_addr = '0;
    shat_load_data = '0;
    probe_in    = '0;
    mic_in      = '0;
    x_in        = '0;
    err_in      = '0;
    sample_idx  = 0;
    anc_min_cycles = 32'h7fffffff;
    anc_max_cycles = 0;
    anc_min_y_cycles = 32'h7fffffff;
    anc_max_y_cycles = 0;
    anc_cycle_sum = 0;
    anc_y_cycle_sum = 0;

    open_dump_files(dump_dir);
    open_matlab_reference_files(vec_dir);

    read_1d_file({vec_dir, "/probe_q23_int.txt"}, NS_ID,   probe_mem);
    read_1d_file({vec_dir, "/z_mic_q23_int.txt"}, NS_ID,   mic_mem);
    read_1d_file({vec_dir, "/x_q23_int.txt"},     NS_ANC,  x_mem);
    read_1d_file({vec_dir, "/d_q23_int.txt"},     NS_ANC,  d_mem);
    read_1d_file({vec_dir, "/s_true_q23_int.txt"}, PATH_LEN, s_true_mem);

    int_mem_to_logic24_ID(NS_ID,    probe_mem, probe_vec);
    int_mem_to_logic24_ID(NS_ID,    mic_mem,   mic_vec);
    int_mem_to_logic24_ANC(NS_ANC,   x_mem,     x_vec);
    int_mem_to_logic24_ANC(NS_ANC,   d_mem,     d_vec);
    int_mem_to_logic24_LEN(PATH_LEN, s_true_mem, s_true);
    
    $readmemh({vec_dir,"/shat_final_q23_hex.txt"}, shat_init);


    repeat (20) @(posedge clk);
    rst_n = 1'b1;
    repeat (5)  @(posedge clk);

    @(posedge clk);
    start_id = 1'b1;
    @(posedge clk);
    start_id = 1'b0;

    for (n = 0; n < NS_ID; n = n + 1) begin
    
      @(posedge clk);
      sample_tick <= 1'b1;
    
      probe_in <= probe_vec[n];
      mic_in   <= mic_vec[n];
      x_in     <= '0;
      err_in   <= '0;
      
      @(posedge clk);
      sample_tick <= 1'b0;

//      do_sample_tick();
      wait (dut.st == dut.DONE);

      //dump_rtl_sample(sample_idx, 1, probe_in, mic_in, x_in, err_in,
      //                y_out, y_valid, id_done, anc_active);
      sample_idx = sample_idx + 1;
    end

    $display("ID phase completed");
    
     wait (dut.st == dut.IDLE);
    @(posedge clk); 
    @(posedge clk);    
    load_shat = 1'b1;
    for (i = 0; i < 750; i = i + 1) begin
      shat_load_addr = i;
      shat_load_data = shat_init[i];
      @(posedge clk);
      if (fd_shat_rtl)
        $fwrite(fd_shat_rtl, "%0d\n", $signed(shat_init[i]));
    end

    load_shat = 1'b0;
    shat_load_addr = '0;
    shat_load_data = '0;
    
    
    
    @(posedge clk);
    start_anc = 1'b1;    
    @(posedge clk);
    start_anc = 1'b0;

    for (k = 0; k < PATH_LEN; k = k + 1)
      y_hist[k] = '0;

    for (n = 0; n < NS_ANC; n = n + 1) begin
      
      @(posedge clk);
      sample_tick <= 1'b1;
    
      
      x_in <= x_vec[n];
      err_in <= '0;
      probe_in <= '0;
      mic_in   <= '0;

      @(posedge clk);
      sample_tick <= 1'b0;

	     // do_sample_tick();
      anc_start_cycle = tb_cycle_count;
      wait (y_valid);
      anc_y_cycles = tb_cycle_count - anc_start_cycle;

      for (k = PATH_LEN-1; k > 0; k = k - 1)
        y_hist[k] = y_hist[k-1];
      y_hist[0] = y_out;

      acc64 = 0;
      for (k = 0; k < PATH_LEN; k = k + 1)
        acc64 = acc64 + mul_q23(s_true[k], y_hist[k]);
      ysec_tb = sat24(acc64);
      err_in <= sat24($signed(d_vec[n]) - $signed(ysec_tb));

      wait (dut.st == dut.DONE);
      anc_sample_cycles = tb_cycle_count - anc_start_cycle;

      if (anc_sample_cycles < anc_min_cycles) anc_min_cycles = anc_sample_cycles;
      if (anc_sample_cycles > anc_max_cycles) anc_max_cycles = anc_sample_cycles;
      if (anc_y_cycles < anc_min_y_cycles) anc_min_y_cycles = anc_y_cycles;
      if (anc_y_cycles > anc_max_y_cycles) anc_max_y_cycles = anc_y_cycles;
      anc_cycle_sum = anc_cycle_sum + anc_sample_cycles;
      anc_y_cycle_sum = anc_y_cycle_sum + anc_y_cycles;

      dump_rtl_sample(sample_idx, 2, probe_in, mic_in, x_in, err_in,
                      y_out, y_valid, id_done, anc_active);
      sample_idx = sample_idx + 1;
    end

    $display("ANC phase completed");

    reopen_rtl_compare_files(dump_dir);

    compare_stream_file("y", fd_y_mat, fd_y_rtl, 20,
                        y_cmp_total, y_cmp_mismatch, y_abs_sum, y_max_abs_err);
    compare_stream_file("e", fd_err_mat, fd_err_rtl, 20,
                        e_cmp_total, e_cmp_mismatch, e_abs_sum, e_max_abs_err);

    if (fd_status) begin
      $fwrite(fd_status,
              "Y_COMPARE total=%0d mismatches=%0d mean_abs_err=%f max_abs_err=%0d\n",
              y_cmp_total, y_cmp_mismatch,
              (y_cmp_total > 0) ? (1.0 * y_abs_sum / y_cmp_total) : 0.0,
              y_max_abs_err);
      $fwrite(fd_status,
              "E_COMPARE total=%0d mismatches=%0d mean_abs_err=%f max_abs_err=%0d\n",
              e_cmp_total, e_cmp_mismatch,
              (e_cmp_total > 0) ? (1.0 * e_abs_sum / e_cmp_total) : 0.0,
              e_max_abs_err);
      $fwrite(fd_status,
              "ANC_CYCLES samples=%0d y_min=%0d y_avg=%f y_max=%0d total_min=%0d total_avg=%f total_max=%0d\n",
              NS_ANC,
              anc_min_y_cycles,
              (NS_ANC > 0) ? (1.0 * anc_y_cycle_sum / NS_ANC) : 0.0,
              anc_max_y_cycles,
              anc_min_cycles,
              (NS_ANC > 0) ? (1.0 * anc_cycle_sum / NS_ANC) : 0.0,
              anc_max_cycles);
    end

    close_dump_files();

    $display("TB finished.");
    $display("Run plot script:");
    $display("python3 plot_anc_rtl_vs_matlab.py --rtl-dir %s --mat-dir %s --fs 24000",
             dump_dir, vec_dir);

    $finish;
  end

`ifdef FSDB
  initial begin
    $fsdbDumpfile("test_fxlms.fsdb");
    $fsdbDumpvars;
    //$fsdbDumpvars("+mda")  ;
  end
`endif 

endmodule
