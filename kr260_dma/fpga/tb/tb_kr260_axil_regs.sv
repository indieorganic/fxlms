`timescale 1ns/1ps
// Unit test for kr260_axil_regs.sv -- the AXI4-Lite replacement for
// kr260_fxlms_regs_bridge.sv's BRAM-based control interface. Drives real
// AXI4-Lite write/read transactions (not a behavioral memory model, since
// there's no BRAM in this design at all) and checks the exact same
// register semantics already validated in tb_kr260_fxlms_regs_bridge.sv,
// adapted for the fact that doorbells here fire on every write (no
// value-change tracking needed -- see kr260_axil_regs.sv's header).
module tb_kr260_axil_regs;
  localparam int PATH_ADDR_W = 10;

  logic ACLK = 0, ARESETN = 0;
  always #5 ACLK = ~ACLK;

  logic [7:0]  AWADDR;
  logic        AWVALID, AWREADY;
  logic [31:0] WDATA;
  logic [3:0]  WSTRB;
  logic        WVALID, WREADY;
  logic [1:0]  BRESP;
  logic        BVALID, BREADY;
  logic [7:0]  ARADDR;
  logic        ARVALID, ARREADY;
  logic [31:0] RDATA;
  logic [1:0]  RRESP;
  logic        RVALID, RREADY;

  logic dma_sw_reset, audio_enable, id_enable, audio_ch_swap, audio_ref_invert, audio_err_invert;
  logic signed [23:0] output_gain_q23;
  logic output_mute;
  logic [7:0] output_gain_ramp_step;
  logic [23:0] limiter_threshold_q23;
  logic [31:0] watchdog_cycles;
  logic heartbeat, record_source_raw;
  logic loopback_enable, loopback_error_select;
  logic wav_replay_enable, wav_record_enable, wav_fabric_reset;
  logic [2:0] mode;
  logic dplant_coef_load;
  logic [PATH_ADDR_W-1:0] dplant_coef_load_addr;
  logic signed [23:0] dplant_coef_load_data;
  logic signed [23:0] p4_x_in, p4_d_in;
  logic p4_sample_commit;
  logic signed [23:0] p4_y_out, p4_e_out;
  logic [31:0] p4_result_count;
  logic core_idle;
  logic load_shat;
  logic [PATH_ADDR_W-1:0] shat_load_addr, shat_read_addr;
  logic signed [23:0] shat_load_data;
  logic signed [23:0] shat_read_data;
  logic busy;
  logic audio_clk_locked, adc_fifo_overflow, adc_fifo_underflow, dac_fifo_overflow, dac_fifo_underflow;
  logic playback_fifo_overflow, playback_fifo_underflow, record_fifo_overflow, record_fifo_underflow;
  logic [3:0] live_faults;
  logic [23:0] adc_peak_q23, dac_peak_q23;
  logic [31:0] id_completed, capture_drop_count;

  kr260_axil_regs #(.PATH_ADDR_W(PATH_ADDR_W)) dut (
    .ACLK(ACLK), .ARESETN(ARESETN),
    .AWADDR(AWADDR), .AWVALID(AWVALID), .AWREADY(AWREADY),
    .WDATA(WDATA), .WSTRB(WSTRB), .WVALID(WVALID), .WREADY(WREADY),
    .BRESP(BRESP), .BVALID(BVALID), .BREADY(BREADY),
    .ARADDR(ARADDR), .ARVALID(ARVALID), .ARREADY(ARREADY),
    .RDATA(RDATA), .RRESP(RRESP), .RVALID(RVALID), .RREADY(RREADY),
    .dma_sw_reset(dma_sw_reset), .audio_enable(audio_enable), .id_enable(id_enable),
    .audio_ch_swap(audio_ch_swap), .audio_ref_invert(audio_ref_invert), .audio_err_invert(audio_err_invert),
    .output_gain_q23(output_gain_q23), .output_mute(output_mute),
    .output_gain_ramp_step(output_gain_ramp_step), .limiter_threshold_q23(limiter_threshold_q23),
    .watchdog_cycles(watchdog_cycles), .heartbeat(heartbeat), .record_source_raw(record_source_raw),
    .loopback_enable(loopback_enable), .loopback_error_select(loopback_error_select),
    .wav_replay_enable(wav_replay_enable), .wav_record_enable(wav_record_enable),
    .wav_fabric_reset(wav_fabric_reset),
    .mode(mode),
    .dplant_coef_load(dplant_coef_load), .dplant_coef_load_addr(dplant_coef_load_addr),
    .dplant_coef_load_data(dplant_coef_load_data),
    .p4_x_in(p4_x_in), .p4_d_in(p4_d_in), .p4_sample_commit(p4_sample_commit),
    .p4_y_out(p4_y_out), .p4_e_out(p4_e_out), .p4_result_count(p4_result_count),
    .core_idle(core_idle),
    .load_shat(load_shat), .shat_load_addr(shat_load_addr), .shat_load_data(shat_load_data),
    .shat_read_addr(shat_read_addr), .shat_read_data(shat_read_data),
    .busy(busy), .audio_clk_locked(audio_clk_locked),
    .adc_fifo_overflow(adc_fifo_overflow), .adc_fifo_underflow(adc_fifo_underflow),
    .dac_fifo_overflow(dac_fifo_overflow), .dac_fifo_underflow(dac_fifo_underflow),
    .playback_fifo_overflow(playback_fifo_overflow), .playback_fifo_underflow(playback_fifo_underflow),
    .record_fifo_overflow(record_fifo_overflow), .record_fifo_underflow(record_fifo_underflow),
    .live_faults(live_faults), .adc_peak_q23(adc_peak_q23), .dac_peak_q23(dac_peak_q23),
    .id_completed(id_completed), .capture_drop_count(capture_drop_count)
  );

  // Byte offsets, mirroring the DUT's own localparams.
  localparam int CW_SCRATCH=8'h00, CW_DMA_RESET=8'h04, CW_AUDIO_ENABLE=8'h08, CW_AUDIO_CTRL=8'h0C,
                 CW_OUTPUT_GAIN=8'h10, CW_OUTPUT_CTRL=8'h14, CW_LIMITER_THRESHOLD=8'h18, CW_ID_ENABLE=8'h1C,
                 CW_WATCHDOG_CYCLES=8'h20, CW_HEARTBEAT_COMMIT=8'h24, CW_COEF_ADDR=8'h28, CW_COEF_DATA=8'h2C,
                 CW_COEF_COMMIT=8'h30, CW_SHAT_READ_ADDR=8'h34, CW_RECORD_SOURCE_RAW=8'h38,
                 CW_STATUS_CLEAR_COMMIT=8'h3C, CW_LOOPBACK_CTRL=8'h64,
                 CW_MODE=8'h68, CW_DPLANT_COEF_ADDR=8'h6C, CW_DPLANT_COEF_DATA=8'h70,
                 CW_DPLANT_COEF_COMMIT=8'h74, CW_P4_X_IN=8'h78, CW_P4_D_IN=8'h7C,
                 CW_P4_SAMPLE_COMMIT=8'h80, CW_WAV_CTRL=8'h94;
  localparam int SW_VERSION=8'h40, SW_AUDIO_STATUS=8'h44, SW_ID_COMPLETED=8'h48, SW_LIVE_FAULTS=8'h4C,
                 SW_ADC_PEAK=8'h50, SW_DAC_PEAK=8'h54, SW_SHAT_READ_DATA=8'h58, SW_CAPTURE_DROP_COUNT=8'h5C,
                 SW_SCRATCH_ECHO=8'h60,
                 SW_P4_Y_OUT=8'h84, SW_P4_E_OUT=8'h88, SW_P4_RESULT_COUNT=8'h8C, SW_CORE_IDLE=8'h90;

  int errors = 0;
  task automatic check(string what, logic [31:0] got, logic [31:0] expect_);
    if (got !== expect_) begin
      $display("FAIL: %s got=0x%08x expect=0x%08x", what, got, expect_);
      errors++;
    end
  endtask

  // Minimal AXI4-Lite master BFM tasks. Each channel's own valid/ready
  // completion is tracked independently and de-asserted the very next
  // cycle it's observed, so there's no dependence on exactly when a
  // simulator re-evaluates combinational logic relative to a same-edge
  // register update -- deliberately avoiding that whole class of subtle,
  // simulator-specific race.
  // Drive/deassert on falling edges, sample handshakes on rising edges.
  // This also avoids Verilator's initial-block NBA-to-blocking conversion.
  task automatic axi_write(logic [7:0] addr, logic [31:0] data);
    bit aw_done = 0, w_done = 0, b_done = 0;
    @(negedge ACLK);
    AWADDR = addr; AWVALID = 1; WDATA = data; WSTRB = 4'hF;
    WVALID = 1; BREADY = 1;
    while (!(aw_done && w_done && b_done)) begin
      @(posedge ACLK);
      if (AWVALID && AWREADY) aw_done = 1;
      if (WVALID && WREADY) w_done = 1;
      if (BVALID && BREADY) b_done = 1;
      @(negedge ACLK);
      if (aw_done) AWVALID = 0;
      if (w_done) WVALID = 0;
      if (b_done) BREADY = 0;
    end
  endtask
  task automatic axi_read(logic [7:0] addr, output logic [31:0] data);
    bit ar_done = 0, r_done = 0;
    @(negedge ACLK); ARADDR = addr; ARVALID = 1; RREADY = 1;
    while (!(ar_done && r_done)) begin
      @(posedge ACLK);
      if (ARVALID && ARREADY) ar_done = 1;
      if (RVALID && RREADY) begin data = RDATA; r_done = 1; end
      @(negedge ACLK);
      if (ar_done) ARVALID = 0;
      if (r_done) RREADY = 0;
    end
  endtask
  initial begin #1ms; $fatal(1, "AXI register test timeout"); end

  logic [31:0] rd;

  initial begin
    AWADDR = '0; AWVALID = 0; WDATA = '0; WSTRB = '0; WVALID = 0; BREADY = 0;
    ARADDR = '0; ARVALID = 0; RREADY = 0;
    busy = 1'b0; audio_clk_locked = 1'b0;
    adc_fifo_overflow = 0; adc_fifo_underflow = 0; dac_fifo_overflow = 0; dac_fifo_underflow = 0;
    playback_fifo_overflow = 0; playback_fifo_underflow = 0; record_fifo_overflow = 0; record_fifo_underflow = 0;
    live_faults = 4'd0; adc_peak_q23 = 24'd0; dac_peak_q23 = 24'd0;
    id_completed = 32'd0; capture_drop_count = 32'd0;
    shat_read_data = 24'sd0;
    p4_y_out = 24'sd0; p4_e_out = 24'sd0; p4_result_count = 32'd0; core_idle = 1'b1;

    repeat (4) @(posedge ACLK);
    ARESETN = 1'b1;
    @(posedge ACLK);

    // Reset-value sanity: real registers, so these hold forever (unlike
    // the BRAM design's transient reset-value caveat).
    check("reset output_mute", output_mute, 1);
    check("reset audio_enable", audio_enable, 0);

    // ---- Plain scalar passthrough ----
    axi_write(CW_AUDIO_ENABLE, 32'd1);
    axi_write(CW_OUTPUT_GAIN, 32'h00_400000); // Q1.23 0.5
    axi_write(CW_AUDIO_CTRL, 32'b011); // ref_invert, ch_swap
    check("audio_enable passthrough", audio_enable, 1);
    check("output_gain passthrough", output_gain_q23, 24'h400000);
    check("ch_swap", audio_ch_swap, 1);
    check("ref_invert", audio_ref_invert, 1);
    check("err_invert", audio_err_invert, 0);

    // ---- VERSION word (real AXI4-Lite read, no scan latency at all) ----
    axi_read(SW_VERSION, rd);
    check("version word", rd, 32'h4658_4C31);

    // ---- AUDIO_STATUS live bit + sticky bits + clear doorbell ----
    audio_clk_locked = 1'b1;
    adc_fifo_overflow = 1'b1;
    @(negedge ACLK);
    adc_fifo_overflow = 1'b0;
    @(posedge ACLK);
    axi_read(SW_AUDIO_STATUS, rd);
    check("audio_status locked+sticky_ovf", rd, 32'b011);
    axi_write(CW_STATUS_CLEAR_COMMIT, 32'd0); // any write clears -- value doesn't matter
    axi_read(SW_AUDIO_STATUS, rd);
    check("audio_status cleared", rd, 32'b001); // still locked, sticky cleared

    // ---- AUDIO_STATUS: new WAV playback/record sticky bits [8:5]
    // (kr260_axil_dma_top.sv's Stage C addition), same latch/clear
    // discipline as the pre-existing adc/dac sticky bits above. ----
    playback_fifo_overflow = 1'b1;
    @(negedge ACLK);
    playback_fifo_overflow = 1'b0;
    record_fifo_underflow = 1'b1;
    @(negedge ACLK);
    record_fifo_underflow = 1'b0;
    @(posedge ACLK);
    axi_read(SW_AUDIO_STATUS, rd);
    // bit0 clk_locked, bit5 playback_ovf_sticky, bit8 record_udf_sticky
    check("audio_status wav sticky set", rd, (1 << 8) | (1 << 5) | 32'b001);
    axi_write(CW_STATUS_CLEAR_COMMIT, 32'd0);
    axi_read(SW_AUDIO_STATUS, rd);
    check("audio_status wav sticky cleared", rd, 32'b001);

    // ---- Heartbeat doorbell: pulses exactly once per write, even for a
    // repeated identical value (the real improvement over the BRAM
    // design's value-change-detection workaround). ----
    fork
      begin: watch_hb
        automatic int pulses = 0;
        repeat (8) begin
          @(posedge ACLK);
          if (heartbeat) pulses++;
        end
        check("heartbeat pulse count", pulses, 1);
      end
      axi_write(CW_HEARTBEAT_COMMIT, 32'd1);
    join

    fork
      begin: watch_hb_repeat
        automatic int pulses = 0;
        repeat (8) begin
          @(posedge ACLK);
          if (heartbeat) pulses++;
        end
        check("heartbeat repeat-value STILL pulses", pulses, 1);
      end
      axi_write(CW_HEARTBEAT_COMMIT, 32'd1); // same value as before -- must still fire
    join

    // ---- ID_ENABLE busy-gate ----
    busy = 1'b1;
    axi_write(CW_ID_ENABLE, 32'd1);
    check("id_enable held off while busy", id_enable, 0);
    busy = 1'b0;
    axi_write(CW_ID_ENABLE, 32'd1);
    check("id_enable accepted once idle", id_enable, 1);

    // ---- Coefficient load: address set, two commits must auto-increment,
    // a repeated commit value must still fire (unlike the BRAM design). ----
    axi_write(CW_COEF_ADDR, 32'd5);
    axi_write(CW_COEF_DATA, 32'sh00_000A); // +10
    axi_write(CW_COEF_COMMIT, 32'd1);
    check("first commit load_addr", shat_load_addr, 5);
    check("first commit load_data", shat_load_data, 32'sh00_000A);

    axi_write(CW_COEF_DATA, 32'sh00_000B); // +11, address counter should now be 6
    axi_write(CW_COEF_COMMIT, 32'd1); // SAME value as before -- must still fire
    check("second commit auto-incremented addr", shat_load_addr, 6);
    check("second commit load_data", shat_load_data, 32'sh00_000B);

    // ---- shat readback passthrough (combinational on the core side) ----
    axi_write(CW_SHAT_READ_ADDR, 32'd42);
    shat_read_data = 24'sd123;
    check("shat_read_addr passthrough", shat_read_addr, 42);
    axi_read(SW_SHAT_READ_DATA, rd);
    check("shat_read_data mirrored to status", rd, 32'sd123);

    // ---- LOOPBACK_CTRL: plain read/write scalar, both bits ----
    check("loopback disabled out of reset", loopback_enable, 0);
    axi_write(CW_LOOPBACK_CTRL, 32'b01);
    check("loopback_enable set", loopback_enable, 1);
    check("loopback_error_select still 0", loopback_error_select, 0);
    axi_read(CW_LOOPBACK_CTRL, rd);
    check("loopback_ctrl readback", rd, 32'b01);
    axi_write(CW_LOOPBACK_CTRL, 32'b11);
    check("loopback_error_select set", loopback_error_select, 1);
    axi_write(CW_LOOPBACK_CTRL, 32'b00);
    check("loopback disabled again", loopback_enable, 0);

    // ---- MODE: reset default is Phase 5 live (2), plain read/write ----
    axi_read(CW_MODE, rd);
    check("mode reset default = Phase 5 live", rd, 2);
    axi_write(CW_MODE, 32'd1);
    check("mode set to Phase 4", mode, 1);

    // ---- MODE widened to 3 bits for WAV (kr260_axil_dma_top.sv's Stage C
    // addition): value 4, and reserved values 5-7, must round-trip through
    // this register exactly like 0-3 always have -- the "force idle"
    // translation for the shared core lives in the top-level wiring, not
    // here, but this register must at minimum store/report the full 3-bit
    // field correctly for that top-level logic to act on. ----
    axi_write(CW_MODE, 32'd4);
    check("mode set to WAV (4)", mode, 4);
    axi_read(CW_MODE, rd);
    check("mode WAV readback", rd, 4);
    axi_write(CW_MODE, 32'd7);
    check("mode set to reserved (7)", mode, 7);
    axi_write(CW_MODE, 32'd2); // restore, matching real hardware discipline

    // ---- WAV_CTRL: reset default disabled, plain read/write, independent
    // bits (kr260_axil_dma_top.sv's Stage C addition). ----
    check("wav_replay_enable disabled out of reset", wav_replay_enable, 0);
    check("wav_record_enable disabled out of reset", wav_record_enable, 0);
    check("wav_fabric_reset disabled out of reset", wav_fabric_reset, 0);
    axi_write(CW_WAV_CTRL, 32'b001);
    check("wav_replay_enable set", wav_replay_enable, 1);
    check("wav_record_enable still 0", wav_record_enable, 0);
    axi_write(CW_WAV_CTRL, 32'b010);
    check("wav_replay_enable cleared", wav_replay_enable, 0);
    check("wav_record_enable set", wav_record_enable, 1);
    axi_write(CW_WAV_CTRL, 32'b100);
    check("wav_fabric_reset set", wav_fabric_reset, 1);
    axi_read(CW_WAV_CTRL, rd);
    check("wav_ctrl readback", rd, 32'b100);
    axi_write(CW_WAV_CTRL, 32'b000);
    check("wav_ctrl all cleared", wav_fabric_reset, 0);

    // REC2 contract and capture length are readable; active capture freezes
    // the bundled frame limit crossing to the audio domain.
    axi_read(8'hA0, rd); check("REC2 capability", rd, 32'h52454332);
    axi_read(8'hA4, rd); check("frame limit reset", rd, 0);
    axi_write(8'hA4, 32'd513);
    axi_read(8'hA4, rd); check("frame limit set", rd, 513);
    axi_write(CW_WAV_CTRL, 32'b010);
    axi_write(8'hA4, 32'd1);
    axi_read(8'hA4, rd); check("frame limit frozen while armed", rd, 513);
    axi_write(CW_WAV_CTRL, 0);
    axi_write(8'hA4, 32'd256);
    axi_read(8'hA4, rd); check("frame limit rearmed", rd, 256);

    // ---- DPLANT_COEF_*: address set, two commits auto-increment (mirrors
    // the existing shat COEF_* doorbell triplet). ----
    axi_write(CW_DPLANT_COEF_ADDR, 32'd7);
    axi_write(CW_DPLANT_COEF_DATA, 32'sh00_0014); // +20
    axi_write(CW_DPLANT_COEF_COMMIT, 32'd1);
    check("dplant first commit addr", dplant_coef_load_addr, 7);
    check("dplant first commit data", dplant_coef_load_data, 32'sh00_0014);
    axi_write(CW_DPLANT_COEF_DATA, 32'sh00_0015); // +21
    axi_write(CW_DPLANT_COEF_COMMIT, 32'd1); // same value as before -- must still fire
    check("dplant second commit auto-incremented addr", dplant_coef_load_addr, 8);

    // ---- P4_X_IN/P4_D_IN/P4_SAMPLE_COMMIT: plain staging + doorbell pulse ----
    axi_write(CW_P4_X_IN, 32'sd100);
    axi_write(CW_P4_D_IN, -32'sd100);
    fork
      begin: watch_commit
        automatic int pulses = 0;
        repeat (8) begin
          @(posedge ACLK);
          if (p4_sample_commit) pulses++;
        end
        check("p4_sample_commit pulse count", pulses, 1);
      end
      axi_write(CW_P4_SAMPLE_COMMIT, 32'd1);
    join
    check("p4_x_in staged", p4_x_in, 32'sd100);
    check("p4_d_in staged", p4_d_in, -32'sd100);

    // ---- P4 status readback: result/idle mirror live inputs directly,
    // no shadow/scanning of any kind (same as every other STATUS word). ----
    p4_y_out = 24'sd555; p4_e_out = -24'sd777; p4_result_count = 32'd42; core_idle = 1'b0;
    axi_read(SW_P4_Y_OUT, rd); check("p4_y_out readback", rd, 32'sd555);
    axi_read(SW_P4_E_OUT, rd); check("p4_e_out readback", rd, -32'sd777);
    axi_read(SW_P4_RESULT_COUNT, rd); check("p4_result_count readback", rd, 42);
    axi_read(SW_CORE_IDLE, rd); check("core_idle readback (0)", rd, 0);
    core_idle = 1'b1;
    axi_read(SW_CORE_IDLE, rd); check("core_idle readback (1)", rd, 1);

    // ---- SCRATCH / SCRATCH_ECHO roundtrip ----
    axi_write(CW_SCRATCH, 32'hDEAD_BEEF);
    axi_read(SW_SCRATCH_ECHO, rd);
    check("scratch echo", rd, 32'hDEAD_BEEF);

    if (errors == 0) $display("KR260_AXIL_REGS_PASS");
    else $fatal(1, "KR260_AXIL_REGS_FAIL: %0d error(s)", errors);
    $finish;
  end
endmodule
