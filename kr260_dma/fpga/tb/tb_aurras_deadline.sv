`timescale 1ns/1ps
module tb_aurras_deadline;
  wire [9:0] read_addr=0; wire signed [23:0] read_data;
  logic clk=0;
  always #5 clk=~clk;
  logic rst_n=0, start_anc=0, sample_tick=0, load_coef=0;
  logic [9:0] coef_addr=0;
  logic signed [23:0] coef_data=0, x_in=0;
  logic idle, y_valid;
  logic signed [23:0] y_out;
  aurras_fixed_fir_core dut (.*);
  int cycles;
  initial begin
    repeat (3) @(negedge clk); rst_n=1;
    for (int k=0;k<750;k++) begin
      @(negedge clk);
      coef_addr=k[9:0]; coef_data=(k==0) ? 24'sd4194304 : 0; load_coef=1;
    end
    @(negedge clk); load_coef=0; start_anc=1;
    @(negedge clk); start_anc=0; x_in=24'sd4194304; sample_tick=1;
    @(negedge clk); sample_tick=0;
    cycles=0;
    while (!y_valid && cycles < 4167) begin @(negedge clk); cycles++; end
    if (!y_valid || y_out !== -24'sd2097152 || cycles >= 4167)
      $fatal(1,"deadline/output failure: cycles=%0d y=%0d",cycles,y_out);
    $display("AURRAS_DEADLINE_PASS cycles=%0d",cycles);
    $finish;
  end
endmodule
