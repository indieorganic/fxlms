`timescale 1ns/1ps

// Processing-system-level smoke test using the Zynq UltraScale+ MPSoC VIP.
// The VIP drives the same HPM0 AXI path used by PetaLinux and models DDR for
// the DMA HP0 port.  No force/deposit is used on the PL datapath.
module tb_fpga_mpsoc_vip;
  localparam logic [39:0] CTRL_BASE       = 40'h00_A000_0000;
  localparam logic [39:0] DMA_BASE        = 40'h00_A002_0000;
  localparam logic [31:0] SRC_ADDR        = 32'h1000_0000;
  localparam logic [31:0] DST_ADDR        = 32'h1000_1000;
  localparam int unsigned TRANSFER_BYTES  = 64;
  localparam int unsigned POLL_LIMIT      = 2000;

  localparam logic [31:0] DMA_CR_RUNSTOP  = 32'h0000_0001;
  localparam logic [31:0] DMA_SR_IDLE     = 32'h0000_0002;
  localparam logic [31:0] DMA_SR_ERR_MASK = 32'h0000_0070;

  logic       RESET_BTN_n;
  wire  [3:0] LED;
  logic [1023:0] source_data;
  logic [1023:0] result_data;
  logic [1023:0] zero_data;
  logic [31:0]   value;
  integer        errors;

  fpga_top dut (
    .RESET_BTN_n (RESET_BTN_n),
    .LED         (LED)
  );

  // The hierarchy below follows the generated design_1 simulation model.
  // DS941 requires por_srstb_reset before every other VIP API call.
  `define PS_VIP dut.design_1_i.zynq_ultra_ps_e_0.inst

  task automatic ps_write32(input logic [39:0] address,
                            input logic [31:0] data);
    logic [1023:0] payload;
    logic [1:0] response;
    begin
      payload = '0;
      payload[(address[3:0] * 8) +: 32] = data;
      `PS_VIP.write_data(address, 8'd4, payload, response);
      if (response != 2'b00) begin
        $error("AXI write failed: address=%h data=%h response=%b",
               address, data, response);
        errors++;
      end
    end
  endtask

  task automatic ps_read32(input  logic [39:0] address,
                           output logic [31:0] data);
    logic [1023:0] payload;
    logic [1:0] response;
    begin
      payload = '0;
      `PS_VIP.read_data(address, 8'd4, payload, response);
      data = payload[(address[3:0] * 8) +: 32];
      if (response != 2'b00) begin
        $error("AXI read failed: address=%h response=%b", address, response);
        errors++;
      end
    end
  endtask

  task automatic wait_dma_idle(input logic [39:0] status_address,
                               input string channel_name);
    logic [31:0] status;
    integer poll;
    begin
      status = '0;
      for (poll = 0; poll < POLL_LIMIT; poll++) begin
        ps_read32(status_address, status);
        if ((status & DMA_SR_ERR_MASK) != 0) begin
          $error("%s DMA error, status=%h", channel_name, status);
          errors++;
          return;
        end
        if ((status & DMA_SR_IDLE) != 0)
          return;
        repeat (4) @(posedge dut.pl_clk);
      end
      $error("%s DMA timeout, final status=%h", channel_name, status);
      errors++;
    end
  endtask

  initial begin
    RESET_BTN_n = 1'b1;
    errors       = 0;
    source_data  = '0;
    result_data  = '0;
    zero_data    = '0;

    // Mandatory DS941 reset sequence, including at least 16 PL clock cycles
    // between assertion and release of the final reset.
    `PS_VIP.por_srstb_reset(1'b1);
    #200;
    `PS_VIP.por_srstb_reset(1'b0);
    `PS_VIP.fpga_soft_reset(4'hf);
    #400;
    `PS_VIP.por_srstb_reset(1'b1);
    `PS_VIP.fpga_soft_reset(4'h0);
    wait (dut.pl_resetn === 1'b1);
    repeat (32) @(posedge dut.pl_clk);

    $display("[TB] Checking external AXI-Lite register block");
    ps_write32(CTRL_BASE + 40'h00, 32'h5a3c_c3a5);
    ps_read32 (CTRL_BASE + 40'h00, value);
    if (value !== 32'h5a3c_c3a5) begin
      $error("scratch mismatch: got %h", value);
      errors++;
    end
    ps_read32(CTRL_BASE + 40'h04, value);
    if (value !== 32'h4658_4c31) begin
      $error("version mismatch: got %h", value);
      errors++;
    end

    $display("[TB] Checking software DMA reset");
    ps_write32(CTRL_BASE + 40'h08, 32'h1);
    repeat (4) @(posedge dut.pl_clk);
    if (dut.dma_resetn !== 1'b0) begin
      $error("DMA reset did not assert");
      errors++;
    end
    ps_write32(CTRL_BASE + 40'h08, 32'h0);
    wait (dut.dma_resetn === 1'b1);
    repeat (16) @(posedge dut.pl_clk);

    for (int byte_index = 0; byte_index < TRANSFER_BYTES; byte_index++)
      source_data[byte_index*8 +: 8] = (8'h31 + byte_index[7:0]) ^ 8'ha5;

    $display("[TB] Loading VIP DDR and starting %0d-byte DMA loopback",
             TRANSFER_BYTES);
    `PS_VIP.write_mem(source_data, SRC_ADDR, TRANSFER_BYTES);
    `PS_VIP.write_mem(zero_data,   DST_ADDR, TRANSFER_BYTES);

    // Simple-mode AXI DMA: arm S2MM before MM2S so stream backpressure is safe.
    ps_write32(DMA_BASE + 40'h30, DMA_CR_RUNSTOP); // S2MM_DMACR
    ps_write32(DMA_BASE + 40'h48, DST_ADDR);       // S2MM_DA
    ps_write32(DMA_BASE + 40'h4c, 32'h0);          // S2MM_DA_MSB
    ps_write32(DMA_BASE + 40'h58, TRANSFER_BYTES); // S2MM_LENGTH

    ps_write32(DMA_BASE + 40'h00, DMA_CR_RUNSTOP); // MM2S_DMACR
    ps_write32(DMA_BASE + 40'h18, SRC_ADDR);       // MM2S_SA
    ps_write32(DMA_BASE + 40'h1c, 32'h0);          // MM2S_SA_MSB
    ps_write32(DMA_BASE + 40'h28, TRANSFER_BYTES); // MM2S_LENGTH

    wait_dma_idle(DMA_BASE + 40'h04, "MM2S");
    wait_dma_idle(DMA_BASE + 40'h34, "S2MM");
    `PS_VIP.read_mem(DST_ADDR, TRANSFER_BYTES, result_data);

    if (result_data[TRANSFER_BYTES*8-1:0] !==
        source_data[TRANSFER_BYTES*8-1:0]) begin
      $error("DMA loopback payload mismatch\nsource=%h\nresult=%h",
             source_data[TRANSFER_BYTES*8-1:0],
             result_data[TRANSFER_BYTES*8-1:0]);
      errors++;
    end

    if (errors == 0) begin
      $display("MPSOC_VIP_TEST: PASS");
      #100;
      $finish;
    end else begin
      $fatal(1, "MPSOC_VIP_TEST: FAIL (%0d errors)", errors);
    end
  end

  initial begin
    #5ms;
    $fatal(1, "MPSOC_VIP_TEST: TIMEOUT");
  end
endmodule
