`timescale 1ns/1ps
// Replays exact recorded core inputs against the real BRAM core. Expected
// outputs come from the independent C Q1.23 oracle, already compared to board.
module tb_fxlms_recorded_replay;
bit clk=0;always #5 clk=~clk;
logic rst=0,tick=0,start=0,load=0;logic[9:0] addr=0;
logic signed[23:0] coef=0,x=0,e=0;wire signed[23:0] y;wire idle,yvalid;
anc_fxlms_24k_bram dut(.clk(clk),.rst_n(rst),.sample_tick(tick),.start_id(1'b0),.start_anc(start),.load_shat(load),.shat_load_addr(addr),.shat_load_data(coef),.id_done(),.shat_read_addr(10'd0),.shat_read_data(),.anc_active(),.idle(idle),.probe_in(24'd0),.mic_in(24'd0),.x_in(x),.err_in(e),.err_valid(1'b1),.y_out(y),.y_valid(yvalid));
integer count=0,cycles,fd,cf,rc,xx,ee,expected,lat,nmax=4096,v,nonzero=0;
string vectors,shat;
initial begin
 if(!$value$plusargs("vectors=%s",vectors)||!$value$plusargs("shat=%s",shat))$fatal(1,"need +vectors and +shat");
 rc=$value$plusargs("frames=%d",nmax);fd=$fopen(vectors,"r");cf=$fopen(shat,"r");if(!fd||!cf)$fatal(1,"missing replay data");
 repeat(10)@(negedge clk);rst=1;wait(idle);@(negedge clk);
 for(int k=0;k<750;k++)begin if($fscanf(cf,"%h\n",v)!=1)$fatal(1,"short shat");load=1;addr=10'(k);coef=24'(v);@(negedge clk);end
 load=0;$fclose(cf);@(negedge clk);start=1;@(negedge clk);start=0;wait(idle);
 while(count<nmax)begin
  rc=$fscanf(fd,"%d %d %d %d\n",xx,ee,expected,lat);if(rc!=4)$fatal(1,"short vector file %d",count);
  @(negedge clk);x=24'(xx);e=24'(ee);tick=1;
  @(negedge clk);tick=0;cycles=0;
  while(!yvalid&&cycles<10000)begin @(negedge clk);cycles++;end
  if(!yvalid||$signed(y)!=expected)$fatal(1,"replay mismatch sample=%d expected=%d rtl=%d cycles=%d",count,expected,$signed(y),cycles);
  // Observer age is zero on accepting tick; y_valid is observed on the next
  // rising edge after assertion, so the sampled age equals this cycle count.
  if(lat>0&&cycles!=lat)$fatal(1,"latency mismatch sample=%d board=%d rtl=%d",count,lat,cycles);
  if(y!=0)nonzero++;count++;wait(idle);
 end
 $fclose(fd);$display("RECORDED_REPLAY_PASS samples=%0d nonzero=%0d latency=%0d",count,nonzero,lat);$finish;
end
initial begin #30s;$fatal(1,"timeout");end
endmodule
