`ifndef TB_DUMP_HELPERS_SVH
`define TB_DUMP_HELPERS_SVH

integer fd_y_rtl;
integer fd_err_rtl;
integer fd_dbg_rtl;
integer fd_y_mat;
integer fd_err_mat;
integer fd_status;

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

task automatic close_dump_files;
  begin
    if (fd_y_rtl)   $fclose(fd_y_rtl);
    if (fd_err_rtl) $fclose(fd_err_rtl);
    if (fd_dbg_rtl) $fclose(fd_dbg_rtl);
    if (fd_y_mat)   $fclose(fd_y_mat);
    if (fd_err_mat) $fclose(fd_err_mat);
    if (fd_status)  $fclose(fd_status);
  end
endtask

task automatic open_matlab_reference_files;
  input string vec_dir;
  string fn;
  begin
    fn = {vec_dir, "/y_q23_int.txt"};
    fd_y_mat = $fopen(fn, "r");
    if (fd_y_mat == 0) begin
      $display("WARNING: matlab reference %s not found; y compare disabled", fn);
    end

    fn = {vec_dir, "/e_q23_int.txt"};
    fd_err_mat = $fopen(fn, "r");
    if (fd_err_mat == 0) begin
      $display("WARNING: matlab reference %s not found; e compare disabled", fn);
    end
  end
endtask

task automatic dump_rtl_sample;
  input int sample_idx;
  input int mode_i;
  input logic signed [23:0] probe_i;
  input logic signed [23:0] mic_i;
  input logic signed [23:0] x_i;
  input logic signed [23:0] err_i;
  input logic signed [23:0] y_i;
  input logic y_valid_i;
  input logic id_done_i;
  input logic anc_active_i;
  begin
    if (fd_dbg_rtl) begin
      $fwrite(fd_dbg_rtl, "%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d\n",
              sample_idx, mode_i, probe_i, mic_i, x_i, err_i, y_i,
              y_valid_i, id_done_i, anc_active_i);
    end
    if (y_valid_i && fd_y_rtl) begin
      $fwrite(fd_y_rtl, "%0d\n", y_i);
    end
    if (fd_err_rtl) begin
      $fwrite(fd_err_rtl, "%0d\n", err_i);
    end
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
  int idx, abs_err;
  begin
    total_count    = 0;
    mismatch_count = 0;
    abs_err_sum    = 0;
    max_abs_err    = 0;
    idx            = 0;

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
        if (rc_ref != rc_dut) begin
          $display("WARNING: stream length mismatch for %s at idx=%0d", name, idx);
        end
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
                   name, idx, dut_val, ref_val, abs_err);
        end
      end
      idx = idx + 1;
    end

    $display("COMPARE %-8s total=%0d mismatches=%0d mean_abs_err=%.3f max_abs_err=%0d",
             name, total_count, mismatch_count,
             (total_count > 0) ? (1.0 * abs_err_sum / total_count) : 0.0,
             max_abs_err);
  end
endtask

`endif
