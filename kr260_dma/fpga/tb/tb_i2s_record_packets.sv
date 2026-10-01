`timescale 1ns/1ps
// REC2 acceptance: packet boundaries, frame markers, finite capture, and
// realistic software stalls. Exercises actual CDC FIFO, no DMA IP model.
module tb_i2s_record_packets;
  bit ac=0,pc=0;
  always #20.345052083 ac=~ac;
  always #5 pc=~pc;
  logic ar=0,pr=0,en=0,ready=0,valid=0,marker=0;
  logic [31:0] limit=0;
  logic signed [23:0] l=0,r=0;
  wire [63:0] data;wire tv,tl,ov,uf;
  int produced=0,received=0,dropped=0,ticks=0,packets=0;
  logic held=0;logic [64:0] held_data;
  i2s_record_stream #(.PACKET_FRAMES(256),.FIFO_DEPTH_LOG2(12),.FINITE_CAPTURE(1)) dut(
    .audio_clk(ac),.audio_rst_n(ar),.sample_left(l),.sample_right(r),
    .sample_valid(valid),.anc_active(marker),.clk(pc),.rst_n(pr),.enable(en),
    .frame_limit(limit),.m_tdata(data),.m_tvalid(tv),.m_tready(ready),
    .m_tlast(tl),.fifo_overflow(ov),.fifo_underflow(uf));
  always @(negedge ac) begin
    if(!ar || !en) begin valid=0;ticks=0;end
    else begin
      valid=0;ticks++;
      if(ticks==1024)begin
        ticks=0;produced++;l=24'(produced);r=-24'(produced);
        marker=(produced%2)==1;valid=1;
      end
    end
  end
  always @(posedge ac) if(ar && ov)dropped++;
  always @(posedge pc) begin
    if(!pr)held=0;
    else begin
      if(held && (!tv || {tl,data}!==held_data))$fatal(1,"AXIS changed under backpressure");
      held=tv && !ready;held_data={tl,data};
      if(tv && ready)begin
        received++;
        if(data[23:0]!==24'(received) || $signed(data[55:32])!==-24'(received))$fatal(1,"sequence/packing at %0d",received);
        if(data[24]!==((received%2)==1))$fatal(1,"marker at %0d",received);
        if(tl!==((received%256==0)||(received==limit)))$fatal(1,"TLAST at %0d",received);
        if(tl)packets++;
      end
      if(uf)$fatal(1,"unexpected underflow");
    end
  end
  task automatic reset_case(input int n);
    en=0;ready=0;ar=0;pr=0;#200;
    produced=0;received=0;dropped=0;packets=0;limit=n;
    @(negedge ac);ar=1;@(negedge pc);pr=1;en=1;ready=1;
  endtask
  task automatic finish_case(input int n);
    wait(received==n);#10000000;
    if(received!=n || dropped || tv)$fatal(1,"finite capture failed n=%0d received=%0d drops=%0d",n,received,dropped);
    if(packets!=(n+255)/256)$fatal(1,"packet count");
    $display("REC2_PASS frames=%0d packets=%0d extra_ADC_frames=%0d drops=%0d",n,packets,produced-n,dropped);
  endtask
  initial begin
    reset_case(0);#1000000;if(tv || dropped)$fatal(1,"zero limit wrote FIFO");
    reset_case(1);finish_case(1);
    reset_case(256);finish_case(256);
    reset_case(513);finish_case(513);
    reset_case(6000);wait(received==256);@(negedge pc);ready=0;
    #50000000;@(negedge pc);ready=1;finish_case(6000);
    // Beyond the finite buffering guarantee must still raise overflow.
    reset_case(5000);@(negedge pc);ready=0;#210000000;
    if(!dropped)$fatal(1,"expected overflow under 210 ms stall");
    $display("REC2_OVERLOAD_DETECTED drops=%0d",dropped);
    $display("I2S_RECORD_PACKETS_PASS");$finish;
  end
  initial begin #1000000000;$fatal(1,"timeout");end
endmodule
