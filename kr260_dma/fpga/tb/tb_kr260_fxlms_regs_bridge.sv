`timescale 1ns/1ps
// Unit test for kr260_fxlms_regs_bridge.sv -- the one genuinely new piece
// of RTL in the KR260 FxLMS port (everything else is reused verbatim from
// zu15mini). Models CTRL_BRAM/STATUS_BRAM as plain behavioral arrays with
// a 1-cycle read latency on the CTRL side (matching the DUT's documented
// assumption for blk_mem_gen's native port with no output register), and
// pokes CTRL_BRAM directly the way axi_bram_ctrl's PS-facing port would.
module tb_kr260_fxlms_regs_bridge;
  localparam int PATH_ADDR_W = 10;
  localparam int NUM_CTRL = 16, NUM_STATUS = 9;

  logic clk = 0, rst_n = 0;
  always #5 clk = ~clk;

  // CTRL_BRAM model: PS-side writes land directly in ctrl_mem[]; the DUT's
  // native port B reads it with 1-cycle latency. Real blk_mem_gen exposes a
  // full 32-bit BYTE address on this pin (confirmed against the actual BD
  // configuration); only bits [10:2] select the word.
  logic [31:0] ctrl_mem [0:511];
  logic [31:0] ctrl_bram_addrb;
  logic [31:0] ctrl_bram_doutb;
  always_ff @(posedge clk) ctrl_bram_doutb <= ctrl_mem[ctrl_bram_addrb[10:2]];

  // STATUS_BRAM model: just observe what the DUT writes.
  logic [31:0] status_bram_addrb;
  logic [31:0] status_bram_dinb;
  logic [31:0] status_mem [0:511];
  always_ff @(posedge clk) status_mem[status_bram_addrb[10:2]] <= status_bram_dinb;

  logic dma_sw_reset, audio_enable, id_enable, audio_ch_swap, audio_ref_invert, audio_err_invert;
  logic signed [23:0] output_gain_q23;
  logic output_mute;
  logic [7:0] output_gain_ramp_step;
  logic [23:0] limiter_threshold_q23;
  logic [31:0] watchdog_cycles;
  logic heartbeat, record_source_raw;
  logic load_shat;
  logic [PATH_ADDR_W-1:0] shat_load_addr, shat_read_addr;
  logic signed [23:0] shat_load_data;
  logic signed [23:0] shat_read_data;
  logic busy;
  logic audio_clk_locked, adc_fifo_overflow, adc_fifo_underflow, dac_fifo_overflow, dac_fifo_underflow;
  logic [3:0] live_faults;
  logic [23:0] adc_peak_q23, dac_peak_q23;
  logic [31:0] id_completed, capture_drop_count;

  kr260_fxlms_regs_bridge #(.PATH_ADDR_W(PATH_ADDR_W)) dut (
    .clk(clk), .rst_n(rst_n),
    .ctrl_bram_addrb(ctrl_bram_addrb), .ctrl_bram_doutb(ctrl_bram_doutb),
    .status_bram_addrb(status_bram_addrb), .status_bram_dinb(status_bram_dinb),
    .dma_sw_reset(dma_sw_reset), .audio_enable(audio_enable), .id_enable(id_enable),
    .audio_ch_swap(audio_ch_swap), .audio_ref_invert(audio_ref_invert), .audio_err_invert(audio_err_invert),
    .output_gain_q23(output_gain_q23), .output_mute(output_mute),
    .output_gain_ramp_step(output_gain_ramp_step), .limiter_threshold_q23(limiter_threshold_q23),
    .watchdog_cycles(watchdog_cycles), .heartbeat(heartbeat), .record_source_raw(record_source_raw),
    .load_shat(load_shat), .shat_load_addr(shat_load_addr), .shat_load_data(shat_load_data),
    .shat_read_addr(shat_read_addr), .shat_read_data(shat_read_data),
    .busy(busy), .audio_clk_locked(audio_clk_locked),
    .adc_fifo_overflow(adc_fifo_overflow), .adc_fifo_underflow(adc_fifo_underflow),
    .dac_fifo_overflow(dac_fifo_overflow), .dac_fifo_underflow(dac_fifo_underflow),
    .live_faults(live_faults), .adc_peak_q23(adc_peak_q23), .dac_peak_q23(dac_peak_q23),
    .id_completed(id_completed), .capture_drop_count(capture_drop_count)
  );

  // Word offsets, mirroring the DUT's own localparams.
  localparam int CW_SCRATCH=0, CW_DMA_RESET=1, CW_AUDIO_ENABLE=2, CW_AUDIO_CTRL=3, CW_OUTPUT_GAIN=4,
                 CW_OUTPUT_CTRL=5, CW_LIMITER_THRESHOLD=6, CW_ID_ENABLE=7, CW_WATCHDOG_CYCLES=8,
                 CW_HEARTBEAT_COMMIT=9, CW_COEF_ADDR=10, CW_COEF_DATA=11, CW_COEF_COMMIT=12,
                 CW_SHAT_READ_ADDR=13, CW_RECORD_SOURCE_RAW=14, CW_STATUS_CLEAR_COMMIT=15;
  localparam int SW_VERSION=0, SW_AUDIO_STATUS=1, SW_ID_COMPLETED=2, SW_LIVE_FAULTS=3, SW_ADC_PEAK=4,
                 SW_DAC_PEAK=5, SW_SHAT_READ_DATA=6, SW_CAPTURE_DROP_COUNT=7, SW_SCRATCH_ECHO=8;

  int errors = 0;
  task automatic check(string what, logic [31:0] got, logic [31:0] expect_);
    if (got !== expect_) begin
      $display("FAIL: %s got=0x%08x expect=0x%08x", what, got, expect_);
      errors++;
    end
  endtask

  // One full CTRL scan pass is NUM_CTRL cycles; give margin.
  task automatic wait_scan(int passes = 1);
    repeat (passes * (NUM_CTRL + 4)) @(posedge clk);
  endtask

  initial begin
    for (int i = 0; i < 512; i++) begin ctrl_mem[i] = '0; status_mem[i] = '0; end
    busy = 1'b0; audio_clk_locked = 1'b0;
    adc_fifo_overflow = 0; adc_fifo_underflow = 0; dac_fifo_overflow = 0; dac_fifo_underflow = 0;
    live_faults = 4'd0; adc_peak_q23 = 24'd0; dac_peak_q23 = 24'd0;
    id_completed = 32'd0; capture_drop_count = 32'd0;
    shat_read_data = 24'sd0;

    repeat (4) @(posedge clk);
    rst_n = 1'b1;

    // Reset-value sanity (see the DUT's header note: these only hold until
    // the first scan pass re-mirrors CTRL_BRAM's actual, here-still-zero,
    // content -- so check them immediately after reset, before one full
    // scan pass has elapsed).
    check("reset output_mute", output_mute, 32'd1);
    check("reset audio_enable", audio_enable, 32'd0);

    // ---- Plain scalar passthrough ----
    ctrl_mem[CW_AUDIO_ENABLE] = 32'd1;
    ctrl_mem[CW_OUTPUT_GAIN]  = 32'h00_400000; // Q1.23 0.5
    ctrl_mem[CW_AUDIO_CTRL]   = 32'b011; // ref_invert, ch_swap
    wait_scan(2);
    check("audio_enable passthrough", audio_enable, 1);
    check("output_gain passthrough", output_gain_q23, 24'h400000);
    check("ch_swap", audio_ch_swap, 1);
    check("ref_invert", audio_ref_invert, 1);
    check("err_invert", audio_err_invert, 0);

    // ---- STATUS_BRAM VERSION word ----
    wait_scan(1);
    check("version word", status_mem[SW_VERSION], 32'h4658_4B31);

    // ---- AUDIO_STATUS live bit + sticky bits + clear doorbell ----
    audio_clk_locked = 1'b1;
    adc_fifo_overflow = 1'b1;
    wait_scan(1);
    adc_fifo_overflow = 1'b0;
    wait_scan(1);
    check("audio_status locked+sticky_ovf", status_mem[SW_AUDIO_STATUS], 32'b011);
    ctrl_mem[CW_STATUS_CLEAR_COMMIT] = 32'd1; // first nonzero write = a real doorbell edge
    wait_scan(2);
    check("audio_status cleared", status_mem[SW_AUDIO_STATUS], 32'b001); // still locked, sticky cleared

    // ---- Heartbeat doorbell: pulses exactly once per distinct value ----
    fork
      begin: watch_hb
        automatic int pulses = 0;
        repeat (NUM_CTRL + 4) begin
          @(posedge clk);
          if (heartbeat) pulses++;
        end
        check("heartbeat pulse count", pulses, 1);
      end
      begin
        ctrl_mem[CW_HEARTBEAT_COMMIT] = 32'd1;
      end
    join

    // Writing the SAME value again must NOT re-pulse (documented doorbell caveat).
    fork
      begin: watch_hb_repeat
        automatic int pulses = 0;
        repeat (NUM_CTRL + 4) begin
          @(posedge clk);
          if (heartbeat) pulses++;
        end
        check("heartbeat repeat-value no pulse", pulses, 0);
      end
      begin
        ctrl_mem[CW_HEARTBEAT_COMMIT] = 32'd1; // same value as before
      end
    join

    // ---- ID_ENABLE busy-gate ----
    busy = 1'b1;
    ctrl_mem[CW_ID_ENABLE] = 32'd1;
    wait_scan(2);
    check("id_enable held off while busy", id_enable, 0);
    busy = 1'b0;
    wait_scan(2);
    check("id_enable accepted once idle", id_enable, 1);

    // ---- Coefficient load: address set, two commits must auto-increment,
    // repeated commit-strobe value must not double-fire. ----
    ctrl_mem[CW_COEF_ADDR] = 32'd5;
    wait_scan(1);
    ctrl_mem[CW_COEF_DATA] = 32'sh00_000A; // +10
    ctrl_mem[CW_COEF_COMMIT] = 32'd1;
    wait_scan(2);
    check("first commit load_addr", shat_load_addr, 5);
    check("first commit load_data", shat_load_data, 32'sh00_000A);

    ctrl_mem[CW_COEF_DATA] = 32'sh00_000B; // +11, same address counter should now be 6
    ctrl_mem[CW_COEF_COMMIT] = 32'd2; // distinct value -- must fire
    wait_scan(2);
    check("second commit auto-incremented addr", shat_load_addr, 6);
    check("second commit load_data", shat_load_data, 32'sh00_000B);

    // A stray re-scan of the unchanged COEF_ADDR word must not reset the
    // auto-incremented active address back to 5.
    wait_scan(2);
    ctrl_mem[CW_COEF_DATA] = 32'sh00_000C;
    ctrl_mem[CW_COEF_COMMIT] = 32'd3;
    wait_scan(2);
    check("third commit keeps incrementing (not reset by re-scan)", shat_load_addr, 7);

    // ---- shat readback passthrough (combinational on the core side) ----
    ctrl_mem[CW_SHAT_READ_ADDR] = 32'd42;
    shat_read_data = 24'sd123;
    wait_scan(2);
    check("shat_read_addr passthrough", shat_read_addr, 42);
    check("shat_read_data mirrored to status", status_mem[SW_SHAT_READ_DATA], 32'sd123);

    if (errors == 0) $display("KR260_FXLMS_REGS_BRIDGE_PASS");
    else $display("KR260_FXLMS_REGS_BRIDGE_FAIL: %0d error(s)", errors);
    $finish;
  end
endmodule
