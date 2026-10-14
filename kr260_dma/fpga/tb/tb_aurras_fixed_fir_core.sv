`timescale 1ns/1ps
module tb_aurras_fixed_fir_core;
  logic [1:0] read_addr=0; wire signed [23:0] read_data;
  logic clk=0;
  always #5 clk=~clk;
  logic rst_n=0, start_anc=0, sample_tick=0, load_coef=0;
  logic [1:0] coef_addr=0;
  logic signed [23:0] coef_data=0, x_in=0;
  logic idle, y_valid;
  logic signed [23:0] y_out;
  aurras_fixed_fir_core #(.TAPS(4)) dut (.*);

  wire signed [23:0] dac_left,dac_right;
  audio_output_stage stage(.audio_clk(clk),.audio_rst_n(rst_n),
    .y_in(y_out),.y_in_valid(y_valid),.gain_q23(24'sd4194304),
    .limiter_threshold_q23(24'd8388607),.mute(1'b0),.force_mute(1'b0),
    .gain_ramp_step(8'd0),.dac_left_q23(dac_left),.dac_right_q23(dac_right),.saturated());
  task automatic coef(input int addr, input int value);
    @(negedge clk);
    coef_addr=addr[1:0]; coef_data=value; load_coef=1;
    @(negedge clk); load_coef=0;
  endtask
  task automatic frame(input int sample, input int expected);
    int cycles;
    @(negedge clk); x_in=sample; sample_tick=1;
    @(negedge clk); sample_tick=0;
    cycles=0;
    while (!y_valid && cycles < 20) begin @(negedge clk); cycles++; end
    if (!y_valid || y_out !== expected || !idle)
      $fatal(1,"frame x=%0d y=%0d expected=%0d cycles=%0d",sample,y_out,expected,cycles);
  endtask
  initial begin
    repeat (3) @(negedge clk); rst_n=1;
    coef(0, 24'sd4194304); // +0.5
    coef(1, 24'sd2097152); // +0.25 one sample later
    coef(2, 0); coef(3, 0);
    repeat(2) @(negedge clk);
    if(read_data!=4194304) $fatal(1,"bank readback tap0");
    read_addr=1;repeat(2) @(negedge clk);
    if(read_data!=2097152) $fatal(1,"bank readback tap1");
    @(negedge clk); start_anc=1;
    @(negedge clk); start_anc=0;
    frame(24'sd4194304, -24'sd2097152);
    frame(24'sd4194304, -24'sd3145728);
    repeat(2) @(negedge clk);
    if(dac_left!==-24'sd1572864 || dac_right!==dac_left) $fatal(1,"FIR/output polarity mismatch");
    frame(0, -24'sd1048576);
    frame(0, 0);
    $display("AURRAS_FIXED_FIR_PASS");
    $finish;
  end
endmodule
