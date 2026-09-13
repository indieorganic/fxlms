`timescale 1ns/1ps
module tb_phase5_top;
  wire serial;
  fpga_top dut(.RESET_BTN_n(1'b1),.LED(),.i2s_dac_mclk(),.i2s_dac_lrclk(),
    .i2s_dac_bclk(),.i2s_dac_sdata(serial),.i2s_adc_mclk(),.i2s_adc_lrclk(),
    .i2s_adc_bclk(),.i2s_adc_sdata(serial));
  int value,nonzero;
  initial begin
    #1us;
    dut.design_1_i.write_reg('h24,2);
    // Reset defaults select automatic loopback; disable replay before
    // arming the protected ID control for this live-mode test.
    dut.design_1_i.write_reg('h0c,0);
    dut.design_1_i.write_reg('h5c,1);
    dut.design_1_i.write_reg('h28,1);
    dut.design_1_i.write_reg('h34,8388607);
    dut.design_1_i.write_reg('h38,0);
    dut.design_1_i.write_reg('h6c,1600000);
    dut.design_1_i.write_reg('h0c,1);
    #4ms;
    // RX (ADC) runs at ~24kHz (~96 frames in 4ms); TX (DAC) runs
    // independently at ~48kHz (~192 frames in 4ms) -- see audio_mmcm.sv's
    // header comment on the dual-domain clocking.
    dut.design_1_i.read_reg('h44,value);if(value<90 || value>102) $fatal(1,"ADC frame counter %d",value);
    dut.design_1_i.read_reg('h48,value);if(value<185 || value>200) $fatal(1,"DAC frame counter %d",value);
    dut.design_1_i.read_reg('h60,value);
    if(value<80) $fatal(1,"top ID not running: %0d",value);
    dut.design_1_i.read_reg('h74,value);if(value) $fatal(1,"top fault %h",value);
    dut.design_1_i.write_reg('h0c,0);
    #100us;
    nonzero=0;
    for(int k=0;k<16;k++) begin
      dut.design_1_i.write_reg('h64,k);dut.design_1_i.read_reg('h68,value);
      if(value!=0)nonzero++;
    end
    if(!nonzero) $fatal(1,"coefficient readback empty");
    dut.design_1_i.write_reg('h5c,0);
    dut.design_1_i.write_reg('h6c,100000);
    dut.design_1_i.write_reg('h0c,1);
    #2ms;
    dut.design_1_i.read_reg('h74,value);if(!(value&8)) $fatal(1,"top watchdog");
    #100us;if(dut.dac_left_q23!==0) $fatal(1,"top fault mute");
    dut.design_1_i.write_reg('h0c,0);
    #100us;dut.design_1_i.read_reg('h74,value);if(value) $fatal(1,"top recovery");
    $display("PHASE5_TOP_PASS");$finish;
  end
  initial begin #20ms;$fatal(1,"top timeout");end
endmodule
