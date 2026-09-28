`timescale 1ns/1ps
// Sticky PL-domain fault monitor. Disable/re-enable starts a fresh session.
// A stopped audio clock is detected by the absence of ADC frame pulses.
module audio_fault_monitor #(
  parameter int FRAME_TIMEOUT_CYCLES=7000,
  // ID can take 3822 cycles at the KR260's ~100 MHz PL clock; keep the
  // deadline below the ~4167-cycle period of one 24 kHz audio frame.
  parameter int PROCESS_TIMEOUT_CYCLES=4096
)(
  input logic clk,rst_n,enable,clock_locked,
  input logic frame_pulse,sample_tick,core_idle,fifo_fault,
  input logic [31:0] watchdog_cycles,
  input logic heartbeat,
  output logic [3:0] faults
);
  logic [31:0] frame_age,process_age,watchdog_age;
  logic processing;
  always_ff @(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
      faults<=0;frame_age<=0;process_age<=0;watchdog_age<=0;processing<=0;
    end else if(!enable) begin
      faults<=0;frame_age<=0;process_age<=0;watchdog_age<=0;processing<=0;
    end else begin
      if(!clock_locked) faults[0]<=1;
      if(fifo_fault) faults[1]<=1;
      if(frame_pulse) frame_age<=0;
      else if(frame_age<FRAME_TIMEOUT_CYCLES) frame_age<=frame_age+1;
      else faults[2]<=1;
      if(sample_tick) begin processing<=1;process_age<=0;end
      else if(processing) begin
        if(core_idle) processing<=0;
        else if(process_age<PROCESS_TIMEOUT_CYCLES-1) process_age<=process_age+1;
        else faults[2]<=1;
      end
      if(heartbeat || watchdog_cycles==0) watchdog_age<=0;
      else if(watchdog_age<watchdog_cycles) watchdog_age<=watchdog_age+1;
      else faults[3]<=1;
    end
  end
endmodule
