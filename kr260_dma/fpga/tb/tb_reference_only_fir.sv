`timescale 1ns/1ps
module tb_reference_only_fir;
  localparam int TAPS=7,AW=3;
  logic clk=0;always #5 clk=~clk;
  logic rst_n=0,load_begin=0,coef_we=0,sample_valid=0,transport_fault=0,stop=0;
  logic [AW-1:0] coef_addr=0;logic signed [23:0] coef_data=0,reference_in=0;
  logic [AW-1:0] coef_read_addr=0;wire signed [23:0] coef_read_data;
  logic [5:0] cfg_fraction=0;logic [16:0] cfg_ramp_step=65536;
  logic [23:0] cfg_limit=65536,cfg_guard=58982;
  wire sample_ready,command_valid,limited,loaded,busy;wire [4:0] faults;wire signed [23:0] command_out;
  reference_only_fir_core #(.TAPS(TAPS)) dut(.*);
  task automatic reset_core;
    @(negedge clk);rst_n=0;load_begin=0;coef_we=0;sample_valid=0;transport_fault=0;stop=0;
    repeat(3) @(negedge clk);rst_n=1;@(negedge clk);
    if(loaded || sample_ready || faults || command_out || command_valid) $fatal(1,"reset contract");
  endtask
  task automatic begin_load;
    @(negedge clk);load_begin=1;@(negedge clk);load_begin=0;
  endtask
  task automatic coefficient(input int address,input int value);
    @(negedge clk);coef_we=1;coef_addr=AW'(address);coef_data=24'(value);
    @(negedge clk);coef_we=0;#1;
    coef_read_addr=AW'(address);repeat(2)@(negedge clk);
    if(!faults && coef_read_data!==24'(value))$fatal(1,"actual coefficient readback");
  endtask
  task automatic load_identity;
    cfg_fraction=0;cfg_ramp_step=65536;cfg_limit=100;cfg_guard=200;
    begin_load();for(int j=0;j<TAPS;j++)coefficient(j,j==0?1:0);
    if(!loaded || !sample_ready || faults) $fatal(1,"load identity");
  endtask
  task automatic frame(input int x,input int y,input int lim,input int fault);
    int cycles;
    if(!sample_ready) $fatal(1,"not ready for frame");
    @(negedge clk);reference_in=24'(x);sample_valid=1;
    @(negedge clk);sample_valid=0;cycles=0;
    while(!command_valid && cycles<2*TAPS+25)begin @(negedge clk);cycles++;end
    if(!command_valid || command_out!==24'(y) || limited!==1'(lim) || faults!==5'(fault))
      $fatal(1,"frame x%d got%d expected%d limited%d/%d fault%h/%h cycles%d",x,command_out,y,limited,lim,faults,fault,cycles);
    if(fault!=1 && cycles!=2*TAPS+20)$fatal(1,"latency %d",cycles);
    if(fault)begin
      repeat(3)@(negedge clk);
      if(command_out || command_valid || sample_ready || !faults)$fatal(1,"fault not latched silent");
    end
  endtask
  string path;int fd,n,frac,step,lim,g,count,rc,c,x,y,limited_exp,fault_exp,tests=0,samples=0;
  initial begin
    if(!$value$plusargs("vectors=%s",path))$fatal(1,"vectors argument required");
    fd=$fopen(path,"r");if(!fd)$fatal(1,"cannot open vectors");
    while(!$feof(fd))begin
      rc=$fscanf(fd,"%d %d %d %d %d %d\n",n,frac,step,lim,g,count);
      if(rc!=6)begin if(!$feof(fd))$fatal(1,"bad header");end
      else begin
        if(n!=TAPS)$fatal(1,"tap mismatch");reset_core();cfg_fraction=6'(frac);cfg_ramp_step=17'(step);cfg_limit=24'(lim);cfg_guard=24'(g);begin_load();
        for(int j=0;j<TAPS;j++)begin rc=$fscanf(fd,"%d\n",c);if(rc!=1)$fatal;coefficient(j,c);end
        if(!loaded || !sample_ready)$fatal(1,"partial load unexpectedly accepted");
        for(int j=0;j<count;j++)begin
          rc=$fscanf(fd,"%d %d %d %d\n",x,y,limited_exp,fault_exp);if(rc!=4)$fatal;
          frame(x,y,limited_exp,fault_exp);samples++;
        end
        tests++;
      end
    end
    $fclose(fd);
    // Configuration changes are explicit transactions, not live coefficient edits.
    reset_core();begin_load();coefficient(1,1);if(faults!=8)$fatal(1,"out-of-order coefficient accepted");
    reset_core();cfg_fraction=31;begin_load();if(faults!=8)$fatal(1,"invalid fraction accepted");
    reset_core();cfg_fraction=0;cfg_ramp_step=0;begin_load();if(faults!=8)$fatal(1,"zero ramp accepted");
    reset_core();load_identity();frame(7,7,0,0);
    // Reload invalidates old history and starts a new startup ramp.
    load_identity();frame(9,9,0,0);
    // Stop/transport faults abort a pending operation with no late valid pulse.
    reset_core();load_identity();
    @(negedge clk);sample_valid=1;reference_in=5;
    @(negedge clk);sample_valid=0;repeat(3)@(negedge clk);transport_fault=1;stop=1;
    @(negedge clk);transport_fault=0;stop=0;
    repeat(2*TAPS+25)begin @(negedge clk);if(command_valid || command_out || sample_ready || faults!=20)$fatal(1,"abort leak");end
    reset_core();load_identity();
    @(negedge clk);sample_valid=1;reference_in=5;@(negedge clk);sample_valid=0;
    coefficient(0,2);if(faults!=8 || command_out)$fatal(1,"live coefficient edit accepted");
    // Reset in flight must suppress completion and require a full reload.
    reset_core();load_identity();@(negedge clk);sample_valid=1;reference_in=5;
    @(negedge clk);sample_valid=0;repeat(4)@(negedge clk);reset_core();
    repeat(2*TAPS+25)begin @(negedge clk);if(command_valid || command_out || loaded)$fatal(1,"reset leak");end
    $display("REFERENCE_ONLY_UNITS_PASS cases=%0d samples=%0d",tests,samples);$finish;
  end
  initial begin #100000000; $fatal(1,"unit timeout");end
endmodule
