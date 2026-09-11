`timescale 1ns/1ps
module tb_phase5_compat;
  bit clk=0;always #6.25 clk=~clk;
  logic rst=0,en=0,load=0;
  logic [1:0] mode=0;
  logic [9:0] addr=0;
  logic signed [23:0] coef=0,plant_coef=0;
  logic [63:0] indata=0;
  logic invalid=0,inlast=0;
  wire [1:0] ready,valid,last,tick,start,ev;
  wire [63:0] data[2];wire [7:0] keep[2];
  wire signed [23:0] x[2],e[2];
  wire idle,yvalid;wire signed [23:0] y;
  int cycles=0;
  always @(negedge clk) cycles++;
  wire outready=(cycles%13!=0);
  fxlms_replay_stream p3(
    .clk(clk),.rst_n(rst),.enable(en && mode==0),.s_tdata(indata),.s_tkeep(8'hff),
    .s_tlast(inlast),.s_tvalid(invalid && mode==0),.s_tready(ready[0]),
    .m_tdata(data[0]),.m_tkeep(keep[0]),.m_tlast(last[0]),.m_tvalid(valid[0]),.m_tready(outready && mode==0),
    .busy(),.sample_valid(),.core_sample_tick(tick[0]),.core_start_anc(start[0]),
    .core_x_in(x[0]),.core_err_in(e[0]),.core_err_valid(ev[0]),.core_idle(idle),.core_y_out(y),.core_y_valid(yvalid));
  fxlms_closed_loop_stream p4(
    .clk(clk),.rst_n(rst),.enable(en && mode==1),.s_tdata(indata),.s_tkeep(8'hff),
    .s_tlast(inlast),.s_tvalid(invalid && mode==1),.s_tready(ready[1]),
    .m_tdata(data[1]),.m_tkeep(keep[1]),.m_tlast(last[1]),.m_tvalid(valid[1]),.m_tready(outready && mode==1),
    .busy(),.sample_valid(),.dplant_coef_load(load),.dplant_coef_load_addr(addr),.dplant_coef_load_data(plant_coef),
    .core_sample_tick(tick[1]),.core_start_anc(start[1]),.core_x_in(x[1]),.core_err_in(e[1]),
    .core_err_valid(ev[1]),.core_idle(idle),.core_y_out(y),.core_y_valid(yvalid));
  fxlms_core_arbiter arb(
    .clk(clk),.rst_n(rst),.mode(mode),.load_shat(load),.shat_load_addr(addr),.shat_load_data(coef),
    .p3_sample_tick(tick[0]),.p4_sample_tick(tick[1]),.p5_sample_tick(1'b0),
    .p3_start_anc(start[0]),.p4_start_anc(start[1]),.p5_start_anc(1'b0),
    .p3_x_in(x[0]),.p4_x_in(x[1]),.p5_x_in(24'd0),.p3_err_in(e[0]),.p4_err_in(e[1]),.p5_err_in(24'd0),
    .p3_err_valid(ev[0]),.p4_err_valid(ev[1]),.p5_err_valid(1'b1),
    .p5_start_id(1'b0),.p5_probe_in(24'd0),.p5_mic_in(24'd0),.shat_read_addr(10'd0),
    .shat_read_data(),.id_done(),.idle(idle),.y_out(y),.y_valid(yvalid));
  logic signed [23:0] xv[48000],dv[48000],yv[48000],evec[48000],sh[750],s[750];
  string dir;int n_samples=512,fd,value,unused;
  initial begin
    if(!$value$plusargs("legacy_vectors=%s",dir))$fatal(1,"vectors missing");
    unused=$value$plusargs("samples=%d",n_samples);
    if(n_samples<1 || n_samples>48000)$fatal(1,"sample count");
    $readmemh({dir,"/x_q23_hex.txt"},xv);$readmemh({dir,"/e_q23_hex.txt"},evec);
    fd=$fopen({dir,"/y_q23_int.txt"},"r");if(!fd)$fatal(1,"y missing");
    for(int k=0;k<48000;k++) begin if($fscanf(fd,"%d",value)!=1)$fatal(1,"short y");yv[k]=value;end
    $fclose(fd);$readmemh({dir,"/d_q23_hex.txt"},dv);
    $readmemh({dir,"/shat_final_q23_hex.txt"},sh);
    fd=$fopen({dir,"/s_true_q23_int.txt"},"r");if(!fd)$fatal(1,"plant missing");
    for(int k=0;k<750;k++) begin if($fscanf(fd,"%d",value)!=1)$fatal(1,"short plant");s[k]=value;end
    $fclose(fd);
    for(int n=0;n<n_samples;n++) if($isunknown({xv[n],dv[n],yv[n],evec[n]})) $fatal(1,"unknown/short legacy vectors");
    for(int m=0;m<2;m++) begin
      @(negedge clk);rst=0;en=0;mode=m;repeat(5)@(negedge clk);rst=1;
      for(int k=0;k<750;k++) begin @(negedge clk);load=1;addr=k;coef=sh[k];plant_coef=s[k];end
      @(negedge clk);load=0;en=1;repeat(5)@(negedge clk);
      for(int n=0;n<n_samples;n++) begin
        indata={16'd0,(m==0?evec[n]:dv[n]),xv[n]};inlast=(n%127==126 || n==n_samples-1);invalid=1;
        do @(posedge clk);while(!ready[m]);
        @(negedge clk);invalid=0;
        do @(posedge clk);while(!(valid[m] && outready));
        if(data[m]!=={16'd0,evec[n],yv[n]} || keep[m]!==8'hff || last[m]!==inlast)
          $fatal(1,"phase%0d mismatch n=%0d got=%h expected=%h",m+3,n,data[m],{16'd0,evec[n],yv[n]});
        @(negedge clk);
      end
      wait(idle);
      $display("PHASE5_COMPAT_PASS phase=%0d samples=%0d",m+3,n_samples);
    end
    $finish;
  end
  initial begin #10s;$fatal(1,"compat timeout");end
endmodule
