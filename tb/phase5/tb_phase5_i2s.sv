`timescale 1ns/1ps
module tb_phase5_i2s;
  bit clk=0;always #20.345052083 clk=~clk;
  logic rst=0,adc=0;
  wire m,b,lr,rise,fall,txdata,valid;
  wire [4:0] pos;
  logic signed [23:0] tl=0,tr=0;
  wire signed [23:0] rl,rr;
  audio_clk_gen gen(clk,rst,m,b,lr,rise,fall,pos);
  i2s_rx rx(clk,rst,lr,rise,pos,adc,rl,rr,valid);
  i2s_tx tx(clk,rst,lr,fall,pos,tl,tr,txdata);
  bit prevlr=0,synced=0;
  int bitnum=0,frames=0,checked=0,bits=0,mclks=0;
  logic [23:0] left_word=0,right_word=0,old_left=0,old_right=0,shift=0;
  realtime last_boundary=0;
  function automatic [23:0] pattern(input int n);
    case(n%8)
      0:return 0;1:return 1;2:return 24'hffffff;3:return 24'h7fffff;
      4:return 24'h800000;5:return 24'h555555;6:return 24'haaaaaa;7:return 24'h123456;
    endcase
  endfunction
  always @(posedge m) if(synced)mclks++;
  always @(negedge b) if(rst) begin
    if(lr!=prevlr) begin
      prevlr=lr;bitnum=0;
      if(!lr) begin
        if(synced) begin
          if(bits!=64 || mclks!=256) $fatal(1,"clock ratios B=%d M=%d",bits,mclks);
          if($realtime-last_boundary<41660 || $realtime-last_boundary>41670)$fatal(1,"frame period");
        end
        last_boundary=$realtime;bits=0;mclks=0;synced=1;
        old_left=left_word;old_right=right_word;
        left_word=pattern(frames);right_word=pattern(frames+3);
        tl=left_word;tr=right_word;frames++;
      end
    end else bitnum++;
    adc=(bitnum>=1 && bitnum<=24)?(lr?right_word[24-bitnum]:left_word[24-bitnum]):0;
    // Change BOTH source channels mid-left-slot. TX must retain the entire
    // stereo pair captured at the start of the frame.
    if(!lr && bitnum==10) begin tl='1;tr='0;end
  end
  always @(posedge b) if(synced) begin
    bits++;
    if(bitnum>=1 && bitnum<=24) begin
      shift={shift[22:0],txdata};
      if(bitnum==24 && shift!==(lr?right_word:left_word))$fatal(1,"TX frame pattern");
    end else if(txdata!==0)$fatal(1,"TX padding");
  end
  always @(negedge clk) if(valid && frames>1) begin
    if(rl!==old_left || rr!==old_right)$fatal(1,"RX pattern %h/%h expected %h/%h",rl,rr,old_left,old_right);
    checked++;
    if(checked==64) begin $display("PHASE5_I2S_PASS frames=%d",checked);$finish;end
  end
  initial begin repeat(5)@(negedge clk);rst=1;#5ms;$fatal(1,"I2S timeout");end
endmodule
