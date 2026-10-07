`timescale 1ns/1ps
// Stop live ANC at different phases while the post-ANC raw capture keeps
// audio enabled. Compare the in-flight transaction with an uninterrupted core.
module tb_live_mode_drain;
  bit clk=0; always #5 clk=~clk;
  logic rst=0, tick=0, start_anc=0, start_id=0, load=0;
  logic [1:0] mode=2;
  wire idle, ref_idle, yv, ref_yv, id_done, ref_id_done;
  wire signed [23:0] y, ref_y;
  logic [9:0] addr=0;
  logic signed [23:0] coef=0;
  logic frame=0;
  wire [3:0] faults;
  int frame_count=0;
  always @(negedge clk) begin
    frame_count=(frame_count+1)%4167;
    frame=(frame_count==0);
  end
  audio_fault_monitor monitor(.clk(clk),.rst_n(rst),.enable(rst),
    .clock_locked(1'b1),.frame_pulse(frame),.sample_tick(tick),
    .core_idle(idle),.fifo_fault(1'b0),.watchdog_cycles(32'd0),
    .heartbeat(1'b0),.faults(faults));
  fxlms_core_arbiter dut(.clk(clk),.rst_n(rst),.mode(mode),
    .load_shat(load),.shat_load_addr(addr),.shat_load_data(coef),
    .p3_sample_tick(1'b0),.p4_sample_tick(1'b0),.p5_sample_tick(tick),
    .p3_start_anc(1'b0),.p4_start_anc(1'b0),.p5_start_anc(start_anc),
    .p3_x_in(24'sd0),.p4_x_in(24'sd0),.p5_x_in(24'sd1048576),
    .p3_err_in(24'sd0),.p4_err_in(24'sd0),.p5_err_in(24'sd524288),
    .p3_err_valid(1'b0),.p4_err_valid(1'b0),.p5_err_valid(1'b1),
    .p5_start_id(start_id),.p5_probe_in(24'sd1048576),.p5_mic_in(24'sd524288),
    .shat_read_addr(10'd0),.shat_read_data(),.id_done(id_done),
    .idle(idle),.y_out(y),.y_valid(yv));
  fxlms_core_arbiter reference_core(.clk(clk),.rst_n(rst),.mode(2'd2),
    .load_shat(load),.shat_load_addr(addr),.shat_load_data(coef),
    .p3_sample_tick(1'b0),.p4_sample_tick(1'b0),.p5_sample_tick(tick),
    .p3_start_anc(1'b0),.p4_start_anc(1'b0),.p5_start_anc(start_anc),
    .p3_x_in(24'sd0),.p4_x_in(24'sd0),.p5_x_in(24'sd1048576),
    .p3_err_in(24'sd0),.p4_err_in(24'sd0),.p5_err_in(24'sd524288),
    .p3_err_valid(1'b0),.p4_err_valid(1'b0),.p5_err_valid(1'b1),
    .p5_start_id(start_id),.p5_probe_in(24'sd1048576),.p5_mic_in(24'sd524288),
    .shat_read_addr(10'd0),.shat_read_data(),.id_done(ref_id_done),
    .idle(ref_idle),.y_out(ref_y),.y_valid(ref_yv));
  task automatic trial(input int stop_cycle, input bit identification, input int destination);
    @(negedge clk);rst=0;tick=0;start_anc=0;start_id=0;mode=2;
    repeat(3) @(negedge clk);rst=1;
    wait(idle && ref_idle);@(negedge clk);
    load=1;addr=0;coef=24'sd4194304;
    @(negedge clk);load=0;
    start_id=identification;start_anc=!identification;
    @(negedge clk);start_id=0;start_anc=0;
    wait(idle && ref_idle);@(negedge clk);tick=1;
    @(negedge clk);tick=0;
    for(int n=1;n<=4200;n++) begin
      if(n==stop_cycle) mode=2'(destination);
      if(yv!==ref_yv || (yv && y!==ref_y)) $fatal(1,"output changed during mode switch");
      @(negedge clk);
    end
    if((|faults) || !idle) $fatal(1,"mode switch wedges core: stop=%0d id=%0d destination=%0d faults=%h idle=%b",stop_cycle,identification,destination,faults,idle);
    for(int k=0;k<1050;k++)
      if(dut.core.w_ctrl[k]!==reference_core.core.w_ctrl[k]) $fatal(1,"controller update mismatch tap %0d",k);
    for(int k=0;k<750;k++)
      if(dut.core.shat[k]!==reference_core.core.shat[k]) $fatal(1,"ID update mismatch tap %0d",k);
    $display("DRAIN_CASE_PASS stop=%0d id=%0d destination=%0d",stop_cycle,identification,destination);
  endtask
  initial begin
    trial(1,0,3);
    for(int dest=0;dest<4;dest++) if(dest!=2) begin
      trial(1,0,dest);trial(500,0,dest);trial(1052,0,dest);
      trial(1053,0,dest);trial(1500,0,dest);trial(3154,0,dest);
      trial(1,1,dest);trial(1000,1,dest);trial(3800,1,dest);
    end
    $display("LIVE_MODE_DRAIN_PASS");$finish;
  end
  initial begin #10ms;$fatal(1,"test timeout");end
endmodule
