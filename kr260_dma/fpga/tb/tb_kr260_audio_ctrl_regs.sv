`timescale 1ns/1ps
// Unit test for kr260_audio_ctrl_regs.sv, mirroring tb_phase5_regs.sv's
// write_reg/read_reg task pattern (from fpga/audio_dma's own verification
// flow) but against this design's much smaller register map.
module tb_kr260_audio_ctrl_regs;
  bit clk = 0; always #6.25 clk = ~clk;
  logic rst_n = 0;
  logic [39:0] awaddr = 0, araddr = 0;
  logic [31:0] wdata = 0;
  logic [3:0] strb = 4'hF;
  logic awvalid = 0, wvalid = 0, arvalid = 0, bready = 1, rready = 1;
  wire awready, wready, bvalid, arready, rvalid;
  wire [1:0] bresp, rresp;
  wire [31:0] rdata;
  wire [31:0] scratch;
  wire dma_sw_reset, audio_enable, replay_enable, record_enable;
  logic audio_clk_locked = 0;
  logic playback_fifo_overflow = 0, playback_fifo_underflow = 0;
  logic record_fifo_overflow = 0, record_fifo_underflow = 0;

  kr260_audio_ctrl_regs dut (
    .s_axi_aclk(clk), .s_axi_aresetn(rst_n),
    .s_axi_awaddr(awaddr), .s_axi_awprot(3'd0), .s_axi_awvalid(awvalid), .s_axi_awready(awready),
    .s_axi_wdata(wdata), .s_axi_wstrb(strb), .s_axi_wvalid(wvalid), .s_axi_wready(wready),
    .s_axi_bresp(bresp), .s_axi_bvalid(bvalid), .s_axi_bready(bready),
    .s_axi_araddr(araddr), .s_axi_arprot(3'd0), .s_axi_arvalid(arvalid), .s_axi_arready(arready),
    .s_axi_rdata(rdata), .s_axi_rresp(rresp), .s_axi_rvalid(rvalid), .s_axi_rready(rready),
    .scratch(scratch), .dma_sw_reset(dma_sw_reset),
    .audio_enable(audio_enable), .audio_clk_locked(audio_clk_locked),
    .playback_fifo_overflow(playback_fifo_overflow), .playback_fifo_underflow(playback_fifo_underflow),
    .record_fifo_overflow(record_fifo_overflow), .record_fifo_underflow(record_fifo_underflow),
    .replay_enable(replay_enable), .record_enable(record_enable)
  );

  task automatic write_reg(input int addr, input int unsigned value);
    @(negedge clk); awaddr = addr; wdata = value; awvalid = 1; wvalid = 1;
    @(negedge clk); awvalid = 0; wvalid = 0;
    wait (bvalid); @(negedge clk);
  endtask
  task automatic read_reg(input int addr, input int unsigned expected);
    @(negedge clk); araddr = addr; arvalid = 1;
    @(negedge clk); arvalid = 0; wait (rvalid);
    if (rdata !== expected) $fatal(1, "register %h got %h expected %h", addr, rdata, expected);
    @(negedge clk);
  endtask

  initial begin
    repeat (4) @(negedge clk); rst_n = 1;

    // Reset defaults: everything disabled, scratch 0.
    read_reg('h00, 0);
    read_reg('h04, 32'h4b52_3630);
    read_reg('h08, 0);
    read_reg('h0c, 0);
    read_reg('h14, 0);
    read_reg('h18, 0);

    // SCRATCH read/write.
    write_reg('h00, 32'hdead_beef);
    read_reg('h00, 32'hdead_beef);

    // DMA_RESET / AUDIO_ENABLE / REPLAY_ENABLE / RECORD_ENABLE round-trip.
    write_reg('h08, 1); read_reg('h08, 1); if (!dma_sw_reset) $fatal(1, "dma_sw_reset");
    write_reg('h08, 0); read_reg('h08, 0);
    write_reg('h0c, 1); read_reg('h0c, 1); if (!audio_enable) $fatal(1, "audio_enable");
    write_reg('h14, 1); read_reg('h14, 1); if (!replay_enable) $fatal(1, "replay_enable");
    write_reg('h18, 1); read_reg('h18, 1); if (!record_enable) $fatal(1, "record_enable");

    // AUDIO_STATUS: live clock-locked bit, sticky FIFO fault bits, cleared
    // by any write.
    read_reg('h10, 0);
    audio_clk_locked = 1; #1; read_reg('h10, 1);
    playback_fifo_overflow = 1; @(negedge clk); playback_fifo_overflow = 0;
    read_reg('h10, 32'h3); // bit0 locked, bit1 playback_overflow sticky
    record_fifo_underflow = 1; @(negedge clk); record_fifo_underflow = 0;
    read_reg('h10, 32'h13); // bit0 locked, bit1 playback_overflow, bit4 record_underflow
    write_reg('h10, 0); // any write clears sticky bits
    read_reg('h10, 32'h1); // only the live locked bit remains

    $display("KR260_AUDIO_CTRL_REGS_PASS");
    $finish;
  end
endmodule
