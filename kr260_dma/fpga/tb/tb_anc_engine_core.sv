`ifndef ENGINE_OBJECTIVE
`define ENGINE_OBJECTIVE 0
`endif
`timescale 1ns/1ps
module tb_anc_engine_core;
  wire [23:0] path_read_data;
`ifndef ENGINE_TAPS
`define ENGINE_TAPS 1024
`define ENGINE_SHAT 750
`define ENGINE_FS 24000
`endif
`ifndef ENGINE_Q
`define ENGINE_Q 14
`define ENGINE_LEGACY 1
`endif
`ifndef ENGINE_CASES
`define ENGINE_CASES 5
`endif
  localparam TAPS=`ENGINE_TAPS, SHAT=`ENGINE_SHAT, FS=`ENGINE_FS;
  logic clk=0; always #5 clk=~clk;
  logic rst_n=0,start_anc=0,sample_tick=0,load_shat=0;
  logic [9:0] shat_addr=0,debug_addr=0;
  logic signed [23:0] shat_data=0,x_in=0,err_in=0,y_out;
  wire [23:0] debug_data;
  wire idle,y_valid;
  anc_engine_core #(.UPDATE_OBJECTIVE(`ENGINE_OBJECTIVE), .WEIGHT_Q(`ENGINE_Q),.LEGACY_PROTECTION(`ENGINE_LEGACY),.TAPS(TAPS),.SHAT_TAPS(SHAT),.FS_HZ(FS)) dut(.*);
  string path;
  integer f,rc,case_id,n,x,e,y,v,cycles,max_cycles=0,tm[0:11],got;
  logic [31:0] lowword;
  task automatic expect_read(input integer count);
    if(rc!=count) $fatal(1,"bad vector input rc=%0d expected=%0d",rc,count);
  endtask
  initial begin
    if(!$value$plusargs("vectors=%s",path)) $fatal(1,"missing vectors");
    f=$fopen(path,"r"); if(!f) $fatal(1,"open vectors");
    repeat(4) @(negedge clk); rst_n=1;
    wait(idle); @(negedge clk);
    for(integer c=0;c<`ENGINE_CASES;c++) begin
      rc=$fscanf(f,"%d %d",case_id,n); expect_read(2);
      for(integer k=0;k<SHAT;k++) begin
        rc=$fscanf(f,"%d",v); expect_read(1);
        load_shat=1; shat_addr=10'(k); shat_data=24'(v*256); @(negedge clk);
      end
      load_shat=0; start_anc=1; @(negedge clk); start_anc=0;
      wait(idle); @(negedge clk);
      // Test-only warm start exercises watchdog behavior independent of convergence.
      for(integer k=0;k<TAPS;k++) begin
        rc=$fscanf(f,"%d",v); expect_read(1); dut.weights[k]=v;
      end
      for(integer j=0;j<n;j++) begin
        rc=$fscanf(f,"%d %d %d",x,e,y); expect_read(3);
        for(integer k=0;k<12;k++) begin rc=$fscanf(f,"%d",tm[k]); expect_read(1); end
        x_in=24'(x*256); err_in=24'(e*256); sample_tick=1;
        @(negedge clk); sample_tick=0; cycles=0;
        while(!y_valid) begin @(negedge clk); cycles++;
          if(cycles>=4096) $fatal(1,"sample deadline"); end
        if(cycles>max_cycles) max_cycles=cycles;
        if(y_out!==24'(y*256)) $fatal(1,"output case=%0d sample=%0d got=%0d want=%0d",c,j,y_out/256,y);
        for(integer k=0;k<12;k++) begin
          debug_addr=10'(750+2*k); #1; lowword={8'b0,debug_data};
          debug_addr=10'(751+2*k); #1; got=$signed(lowword|({24'b0,debug_data[7:0]}<<24));
          if(got!==tm[k]) $fatal(1,"telemetry case=%0d sample=%0d field=%0d got=%0d want=%0d",c,j,k,got,tm[k]);
        end
        @(negedge clk);
      end
      for(integer k=0;k<TAPS;k++) begin
        rc=$fscanf(f,"%d",v); expect_read(1);
        if(dut.weights[k]!==v) $fatal(1,"weight case=%0d tap=%0d got=%0d want=%0d",c,k,dut.weights[k],v);
      end
      $display("ENGINE_CASE_PASS case=%0d samples=%0d",c,n);
    end
    $display("ANC_ENGINE_BITEXACT_PASS taps=%0d shat=%0d fs=%0d max_cycles=%0d",TAPS,SHAT,FS,max_cycles);
    $finish;
  end
endmodule
