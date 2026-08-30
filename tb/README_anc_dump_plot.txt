1) Include tb_dump_helpers.svh in your SystemVerilog testbench:
   `include "tb_dump_helpers.svh"

2) Open dump files near testbench start:
   string dump_dir = "rtl_dump";
   string vec_dir  = "rtl_vectors_24k";
   open_dump_files(dump_dir);
   open_matlab_reference_files(vec_dir);

3) Call dump_rtl_sample once per sample tick, for example:
   int sample_idx;
   sample_idx = 0;

   dump_rtl_sample(sample_idx,
                   dut.anc_active ? 2 : 1,
                   probe, mic, x, err, y, y_valid, dut.id_done, dut.anc_active);
   sample_idx++;

4) At end of sim, close files:
   close_dump_files();

5) Plot:
   python3 /mnt/data/plot_anc_rtl_vs_matlab.py        --rtl-dir rtl_dump        --mat-dir rtl_vectors_24k        --fs 24000

Expected MATLAB reference files:
- y_q23_int.txt
- e_q23_int.txt

Expected RTL dump files created by the TB:
- y_rtl_q23.txt
- err_rtl_q23.txt
- dbg_rtl.csv
