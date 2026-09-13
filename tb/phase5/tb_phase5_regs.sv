`timescale 1ns/1ps
module tb_phase5_regs;
  bit clk=0;always #6.25 clk=~clk;
  logic rst=0;
  logic [39:0] awaddr=0,araddr=0;
  logic [31:0] wdata=0;
  logic [3:0] strb=15;
  logic awvalid=0,wvalid=0,arvalid=0,bready=1,rready=1;
  wire awready,wready,bvalid,arready,rvalid;
  wire [1:0] bresp,rresp;
  wire [31:0] rdata;
  wire replay_enable,id_enable,heartbeat;
  wire loopback_enable,loopback_error_select;
  wire [3:0] loopback_volume;
  wire [31:0] watchdog;
  wire [9:0] readaddr;
  axi_control_regs dut(
    .s_axi_aclk(clk),.s_axi_aresetn(rst),.s_axi_awaddr(awaddr),.s_axi_awprot(3'd0),
    .s_axi_awvalid(awvalid),.s_axi_awready(awready),.s_axi_wdata(wdata),.s_axi_wstrb(strb),
    .s_axi_wvalid(wvalid),.s_axi_wready(wready),.s_axi_bresp(bresp),.s_axi_bvalid(bvalid),.s_axi_bready(bready),
    .s_axi_araddr(araddr),.s_axi_arprot(3'd0),.s_axi_arvalid(arvalid),.s_axi_arready(arready),
    .s_axi_rdata(rdata),.s_axi_rresp(rresp),.s_axi_rvalid(rvalid),.s_axi_rready(rready),
    .scratch(),.dma_sw_reset(),.replay_enable(replay_enable),.replay_busy(1'b0),.replay_sample_valid(1'b0),
    .coef_load(),.coef_load_addr(),.coef_load_data(),.dplant_coef_load(),.dplant_coef_load_addr(),.dplant_coef_load_data(),
    .mode(),.audio_enable(),.audio_clk_locked(1'b1),.adc_fifo_overflow(1'b0),.adc_fifo_underflow(1'b0),
    .dac_fifo_overflow(1'b0),.dac_fifo_underflow(1'b0),.audio_ch_swap(),.audio_ref_invert(),.audio_err_invert(),
    .output_gain_q23(),.output_mute(),.output_gain_ramp_step(),.limiter_threshold_q23(),.record_enable(),
    .adc_frame_pulse(1'b0),.dac_frame_pulse(1'b0),.saturation_pulse(1'b0),.capture_drop_count(32'd0),
    .adc_peak_q23(24'd0),.dac_peak_q23(24'd0),.id_enable(id_enable),.id_completed(32'd123),
    .shat_read_addr(readaddr),.shat_read_data(-24'sd7),.watchdog_cycles(watchdog),.heartbeat(heartbeat),.live_faults(4'b1010),
    .loopback_enable(loopback_enable),.loopback_error_select(loopback_error_select),
    .loopback_volume(loopback_volume));
  task automatic write_reg(input int addr,value,input bit data_first);
    @(negedge clk);awaddr=addr;wdata=value;
    if(data_first) begin
      wvalid=1;do @(negedge clk);while(!wready && !dut.w_pending);wvalid=0;
      repeat(3) @(negedge clk);awvalid=1;@(negedge clk);awvalid=0;
    end else begin
      awvalid=1;@(negedge clk);awvalid=0;
      repeat(3) @(negedge clk);wvalid=1;@(negedge clk);wvalid=0;
    end
    wait(bvalid);@(negedge clk);
  endtask
  task automatic read_reg(input int addr,value);
    @(negedge clk);araddr=addr;arvalid=1;
    @(negedge clk);arvalid=0;wait(rvalid);
    if(rdata!==value) $fatal(1,"register %h got %h expected %h",addr,rdata,value);
    @(negedge clk);
  endtask
  initial begin
    repeat(4) @(negedge clk);rst=1;
    // Reset enters the standalone loopback mode: replay_enable=1,
    // mode=3, and LOOPBACK_CTRL.enable=1. ID_ENABLE remains protected
    // until replay is explicitly disabled.
    read_reg('h24,3);read_reg('hc,1);read_reg('h7c,1);
    read_reg('h5c,0);write_reg('h5c,1,0);read_reg('h5c,0);
    write_reg('hc,0,1);write_reg('h5c,1,0);read_reg('h5c,1);
    write_reg('hc,0,0);write_reg('h5c,0,1);read_reg('h5c,0);
    write_reg('h64,749,0);if(readaddr!=749)$fatal(1,"read address");
    read_reg('h68,-7);read_reg('h60,123);
    write_reg('h6c,123456,1);read_reg('h6c,123456);read_reg('h74,10);
    read_reg('h7c,1);write_reg('h7c,3,0);read_reg('h7c,3);write_reg('h7c,0,0);read_reg('h7c,0);
    read_reg('h80,'hF);write_reg('h80,5,0);read_reg('h80,5);write_reg('h80,'hF,0);read_reg('h80,'hF);
    $display("PHASE5_REGS_PASS");$finish;
  end
  initial begin #1ms;$fatal(1,"register timeout");end
endmodule
