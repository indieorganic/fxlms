`timescale 1ns/1ps
// KR260 FxLMS control/coefficient interface, built entirely on two plain
// dual-port BRAMs (each fronted by a Xilinx axi_bram_ctrl on the PS side,
// wired in the block design -- see docs/kr260_fxlms_live_anc_port.md) --
// deliberately NOT a custom AXI4-Lite register slave. A hand-written
// AXI4-Lite slave (kr260_audio_ctrl_regs.sv) hard-hung this exact board on
// every single access, root cause never found; this module only ever does
// plain synchronous BRAM port reads/writes, the same safety class as the
// axi_gpio swap that fixed that hang, just with far more register/
// coefficient capacity than axi_gpio's 4-out/8-in bits could ever give us.
//
// CTRL_BRAM: PS writes config words via its own axi_bram_ctrl port; this
// module continuously round-robin READS every word on the other (native)
// port, one word per cycle, and shadows each into its own register. A
// full scan takes NUM_CTRL cycles (tens of ns at pl_clk) -- utterly
// negligible next to a ~41.6us audio sample period or a software register
// write (microseconds, dominated by syscall/mmap overhead), so treating
// "the shadow is a few cycles stale" as instantaneous is safe.
//
// STATUS_BRAM: this module continuously WRITES every status word (round-
// robin, one per cycle) from live core/fault signals; PS reads it back via
// its own axi_bram_ctrl port. No CDC anywhere in this module -- both BRAM
// native ports and every input here are already pl_clk domain (matching
// how axi_control_regs.sv's own inputs were already pl_clk domain in the
// zu15mini design).
//
// Doorbell caveat: a plain memory word has no native "a write just
// happened" pulse (unlike AXI4-Lite's wvalid/wready), so pulse-type
// actions (coefficient commit, heartbeat, sticky-status clear, and
// setting a *new* coefficient load address) are detected by comparing
// each CTRL_BRAM word against its own previously-seen value every scan
// pass. This means writing the SAME value twice in a row to one of these
// specific words is silently not a new event -- acceptable for
// HEARTBEAT_COMMIT/STATUS_CLEAR_COMMIT/COEF_COMMIT (software should
// always write a fresh, distinct value, e.g. a free-running counter) but
// worth remembering if this convention is extended to new doorbell words
// later.
module kr260_fxlms_regs_bridge #(
  parameter int unsigned PATH_ADDR_W = 10, // $clog2(750), matches anc_fxlms_24k_bram's PATH_LEN=750
  parameter logic [31:0] VERSION_VALUE = 32'h4658_4B31 // "FXK1"
) (
  input  logic clk,
  input  logic rst_n,

  // CTRL_BRAM / STATUS_BRAM native port B: blk_mem_gen exposes a full
  // 32-bit BYTE address on these pins when paired with axi_bram_ctrl
  // (regardless of the actual 512-word depth configured), matching
  // axi_bram_ctrl's own AXI4 byte-addressing convention -- confirmed
  // against the actual IP configuration during BD bring-up (see
  // extend_bd_fxlms.tcl). Only bits [10:2] are meaningful (word index into
  // the 512-word memory); bits[1:0] are always 0 (word-aligned) and
  // bits[31:11] are always 0. enb/web are tied off entirely in the block
  // design (enb=1 always; web=0 for CTRL_BRAM, =4'hF for STATUS_BRAM) --
  // not exposed as ports here at all.
  output logic [31:0] ctrl_bram_addrb,
  input  logic [31:0] ctrl_bram_doutb,
  output logic [31:0] status_bram_addrb,
  output logic [31:0] status_bram_dinb,

  // Plain scalar config outputs, to the rest of kr260_fxlms_top.sv.
  output logic        dma_sw_reset,
  output logic        audio_enable,
  output logic        id_enable,
  output logic        audio_ch_swap,
  output logic        audio_ref_invert,
  output logic        audio_err_invert,
  output logic signed [23:0] output_gain_q23,
  output logic         output_mute,
  output logic [7:0]   output_gain_ramp_step,
  output logic [23:0]  limiter_threshold_q23,
  output logic [31:0]  watchdog_cycles,
  output logic         heartbeat,
  output logic         record_source_raw,

  // Coefficient load (to fxlms_core_arbiter).
  output logic         load_shat,
  output logic [PATH_ADDR_W-1:0] shat_load_addr,
  output logic signed [23:0]     shat_load_data,
  output logic [PATH_ADDR_W-1:0] shat_read_addr,
  input  logic signed [23:0]     shat_read_data,

  // Live status/fault inputs, all pl_clk domain already.
  input  logic         busy, // gates ID_ENABLE writes, mirroring axi_control_regs.sv's !replay_busy gate
  input  logic         audio_clk_locked,
  input  logic         adc_fifo_overflow,
  input  logic         adc_fifo_underflow,
  input  logic         dac_fifo_overflow,
  input  logic         dac_fifo_underflow,
  input  logic [3:0]   live_faults,
  input  logic [23:0]  adc_peak_q23,
  input  logic [23:0]  dac_peak_q23,
  input  logic [31:0]  id_completed,
  input  logic [31:0]  capture_drop_count
);

  // ---------------------------------------------------------------------
  // CTRL_BRAM word map (PS write, this module read).
  // ---------------------------------------------------------------------
  localparam int CW_SCRATCH             = 0;
  localparam int CW_DMA_RESET           = 1;
  localparam int CW_AUDIO_ENABLE        = 2;
  localparam int CW_AUDIO_CTRL          = 3; // bit0 ch_swap, bit1 ref_invert, bit2 err_invert
  localparam int CW_OUTPUT_GAIN         = 4; // signed [23:0]
  localparam int CW_OUTPUT_CTRL         = 5; // bit0 mute, [15:8] ramp step
  localparam int CW_LIMITER_THRESHOLD   = 6; // [23:0]
  localparam int CW_ID_ENABLE           = 7;
  localparam int CW_WATCHDOG_CYCLES     = 8;
  localparam int CW_HEARTBEAT_COMMIT    = 9;  // doorbell: any change = 1 heartbeat pulse
  localparam int CW_COEF_ADDR           = 10; // doorbell: any change = (re)load the active load-address counter
  localparam int CW_COEF_DATA           = 11; // plain: staged Q1.23 coefficient value
  localparam int CW_COEF_COMMIT         = 12; // doorbell: any change = commit COEF_DATA at the active address, then address++
  localparam int CW_SHAT_READ_ADDR      = 13;
  localparam int CW_RECORD_SOURCE_RAW   = 14;
  localparam int CW_STATUS_CLEAR_COMMIT = 15; // doorbell: any change = clear sticky FIFO fault bits
  localparam int NUM_CTRL               = 16;

  // ---------------------------------------------------------------------
  // STATUS_BRAM word map (this module write, PS read).
  // ---------------------------------------------------------------------
  localparam int SW_VERSION            = 0;
  localparam int SW_AUDIO_STATUS       = 1; // bit0 clk_locked (live), bits[4:1] sticky adc/dac ovf/udf
  localparam int SW_ID_COMPLETED       = 2;
  localparam int SW_LIVE_FAULTS        = 3;
  localparam int SW_ADC_PEAK           = 4;
  localparam int SW_DAC_PEAK           = 5;
  localparam int SW_SHAT_READ_DATA     = 6;
  localparam int SW_CAPTURE_DROP_COUNT = 7;
  localparam int SW_SCRATCH_ECHO       = 8; // loops CW_SCRATCH back -- a trivial end-to-end sanity word for the very first bare hardware test
  localparam int NUM_STATUS            = 9;

  // ---------------------------------------------------------------------
  // CTRL_BRAM round-robin reader. blk_mem_gen native port, no output
  // register (Register_PortB_Output_of_Memory_Primitives=false in the BD
  // script): 1-cycle read latency, address registered at the memory this
  // cycle, data valid on doutb next cycle. Confirm this against the actual
  // IP configuration during bring-up if timing looks off.
  // ---------------------------------------------------------------------
  logic [8:0] ctrl_scan_addr, ctrl_scan_addr_d1;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      ctrl_scan_addr    <= '0;
      ctrl_scan_addr_d1 <= '0;
    end else begin
      ctrl_scan_addr    <= (ctrl_scan_addr == NUM_CTRL - 1) ? '0 : ctrl_scan_addr + 1'b1;
      ctrl_scan_addr_d1 <= ctrl_scan_addr;
    end
  end
  assign ctrl_bram_addrb = {21'd0, ctrl_scan_addr, 2'b00}; // word index -> byte address

  // Plain (non-doorbell) scalar shadows: unconditionally re-mirrored every
  // scan pass, which is correct for persistent level-holding config bits.
  logic [31:0] scratch_r, dma_reset_r, audio_enable_r, audio_ctrl_r;
  logic [31:0] output_gain_r, output_ctrl_r, limiter_threshold_r;
  logic [31:0] id_enable_r, watchdog_cycles_r, coef_data_r, shat_read_addr_r, record_source_raw_r;

  // Doorbell "last seen" shadows and the pulses/reload they trigger.
  logic [31:0] heartbeat_commit_last, coef_commit_last, status_clear_commit_last, coef_addr_last;
  logic [PATH_ADDR_W-1:0] active_coef_addr;
  logic status_clear_pulse;
  logic load_shat_r;
  logic [PATH_ADDR_W-1:0] shat_load_addr_r;
  logic signed [23:0] shat_load_data_r;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      scratch_r <= '0; dma_reset_r <= '0; audio_enable_r <= '0; audio_ctrl_r <= '0;
      output_gain_r <= '0;
      // NOTE this default only holds for the ~NUM_CTRL cycles (tens of ns)
      // before the first full scan pass re-mirrors whatever CTRL_BRAM
      // itself actually contains -- unlike axi_control_regs.sv's registers,
      // CTRL_BRAM is real memory with its own persistent (possibly stale
      // or uninitialized) content, not something this reset can control.
      // The real safety net is procedural: software must write known-safe
      // values (mute=1, AUDIO_ENABLE=0, gain=0) to CTRL_BRAM as its first
      // action on attach, before ever touching AUDIO_ENABLE -- see
      // docs/kr260_fxlms_live_anc_port.md. This mirrors the original
      // design's own equivalent discipline (fxlms_core_arbiter.sv's header
      // comment: every FxLMS test tool already pulses DMA_RESET at startup
      // for the analogous reason).
      output_ctrl_r <= 32'h0000_0001;
      limiter_threshold_r <= 32'h00FF_FFFF;
      id_enable_r <= '0; watchdog_cycles_r <= '0; coef_data_r <= '0;
      shat_read_addr_r <= '0; record_source_raw_r <= '0;

      heartbeat_commit_last <= '0; coef_commit_last <= '0; status_clear_commit_last <= '0;
      coef_addr_last <= '0; active_coef_addr <= '0;
      status_clear_pulse <= 1'b0; load_shat_r <= 1'b0; heartbeat <= 1'b0;
      shat_load_addr_r <= '0; shat_load_data_r <= '0;
    end else begin
      // One-cycle-pulse outputs default low each cycle, set below when the
      // scanner lands on the relevant word.
      status_clear_pulse <= 1'b0;
      load_shat_r         <= 1'b0;
      heartbeat            <= 1'b0;

      case (ctrl_scan_addr_d1)
        CW_SCRATCH:           scratch_r <= ctrl_bram_doutb;
        CW_DMA_RESET:         dma_reset_r <= ctrl_bram_doutb;
        CW_AUDIO_ENABLE:      audio_enable_r <= ctrl_bram_doutb;
        CW_AUDIO_CTRL:        audio_ctrl_r <= ctrl_bram_doutb;
        CW_OUTPUT_GAIN:       output_gain_r <= ctrl_bram_doutb;
        CW_OUTPUT_CTRL:       output_ctrl_r <= ctrl_bram_doutb;
        CW_LIMITER_THRESHOLD: limiter_threshold_r <= ctrl_bram_doutb;
        // Only accept a new ID_ENABLE while the core isn't mid-session,
        // mirroring axi_control_regs.sv's `!replay_enable && !replay_busy` gate.
        CW_ID_ENABLE:         if (!busy) id_enable_r <= ctrl_bram_doutb;
        CW_WATCHDOG_CYCLES:   watchdog_cycles_r <= ctrl_bram_doutb;
        CW_COEF_DATA:         coef_data_r <= ctrl_bram_doutb;
        CW_SHAT_READ_ADDR:    shat_read_addr_r <= ctrl_bram_doutb;
        CW_RECORD_SOURCE_RAW: record_source_raw_r <= ctrl_bram_doutb;

        CW_HEARTBEAT_COMMIT: begin
          if (ctrl_bram_doutb != heartbeat_commit_last) heartbeat <= 1'b1;
          heartbeat_commit_last <= ctrl_bram_doutb;
        end
        CW_COEF_ADDR: begin
          // A *new* address value (re)seeds the active load counter without
          // disturbing it on every routine re-scan of an unchanged word --
          // otherwise the auto-increment below would be clobbered by this
          // same case arm re-firing ~NUM_CTRL cycles later.
          if (ctrl_bram_doutb != coef_addr_last) active_coef_addr <= ctrl_bram_doutb[PATH_ADDR_W-1:0];
          coef_addr_last <= ctrl_bram_doutb;
        end
        CW_COEF_COMMIT: begin
          if (ctrl_bram_doutb != coef_commit_last) begin
            load_shat_r      <= 1'b1;
            shat_load_addr_r <= active_coef_addr;
            shat_load_data_r <= coef_data_r[23:0];
            active_coef_addr <= active_coef_addr + 1'b1;
          end
          coef_commit_last <= ctrl_bram_doutb;
        end
        CW_STATUS_CLEAR_COMMIT: begin
          if (ctrl_bram_doutb != status_clear_commit_last) status_clear_pulse <= 1'b1;
          status_clear_commit_last <= ctrl_bram_doutb;
        end
        default: ;
      endcase
    end
  end

  assign dma_sw_reset          = dma_reset_r[0];
  assign audio_enable          = audio_enable_r[0];
  assign id_enable             = id_enable_r[0];
  assign audio_ch_swap         = audio_ctrl_r[0];
  assign audio_ref_invert      = audio_ctrl_r[1];
  assign audio_err_invert      = audio_ctrl_r[2];
  assign output_gain_q23       = output_gain_r[23:0];
  assign output_mute           = output_ctrl_r[0];
  assign output_gain_ramp_step = output_ctrl_r[15:8];
  assign limiter_threshold_q23 = limiter_threshold_r[23:0];
  assign watchdog_cycles       = watchdog_cycles_r;
  assign record_source_raw     = record_source_raw_r[0];
  assign shat_read_addr        = shat_read_addr_r[PATH_ADDR_W-1:0];
  assign load_shat             = load_shat_r;
  assign shat_load_addr        = shat_load_addr_r;
  assign shat_load_data        = shat_load_data_r;

  // ---------------------------------------------------------------------
  // Sticky FIFO fault bits, cleared only by an explicit STATUS_CLEAR_COMMIT
  // doorbell -- mirrors axi_control_regs.sv's AUDIO_STATUS convention.
  // ---------------------------------------------------------------------
  logic adc_ovf_sticky, adc_udf_sticky, dac_ovf_sticky, dac_udf_sticky;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      adc_ovf_sticky <= 1'b0; adc_udf_sticky <= 1'b0;
      dac_ovf_sticky <= 1'b0; dac_udf_sticky <= 1'b0;
    end else begin
      if (status_clear_pulse) begin
        adc_ovf_sticky <= 1'b0; adc_udf_sticky <= 1'b0;
        dac_ovf_sticky <= 1'b0; dac_udf_sticky <= 1'b0;
      end
      if (adc_fifo_overflow)  adc_ovf_sticky <= 1'b1;
      if (adc_fifo_underflow) adc_udf_sticky <= 1'b1;
      if (dac_fifo_overflow)  dac_ovf_sticky <= 1'b1;
      if (dac_fifo_underflow) dac_udf_sticky <= 1'b1;
    end
  end
  wire [31:0] audio_status_word = {27'd0, dac_udf_sticky, dac_ovf_sticky, adc_udf_sticky, adc_ovf_sticky, audio_clk_locked};

  // ---------------------------------------------------------------------
  // STATUS_BRAM round-robin writer.
  //
  // Gated by a prescaler (one write every PRESCALE_W2 cycles, not every
  // single cycle): a real True Dual Port BRAM resolves a same-address
  // read/write collision deterministically, but only when the two ports'
  // accesses are not locked into a fixed relative timing -- a bare-metal
  // free-running writer visiting every address every single cycle can end
  // up in a stable, repeating phase relationship against a very regular
  // software poll loop (or even axi_bram_ctrl's own fixed-latency read
  // pipeline), making the resulting collision value look "stuck" rather
  // than occasional. Confirmed on real KR260 hardware: a tight userspace
  // read loop on STATUS_BRAM's VERSION word (a word that is otherwise a
  // hardcoded constant, rewritten every scan pass without exception) read
  // back wrong on ~99.9% of iterations, always settling on one fixed wrong
  // value per mmap session -- the signature of exactly this kind of
  // aliasing, not of noise. Slowing the scanner down to roughly one write
  // per 4us (still >10x faster than any real status consumer needs) breaks
  // the alignment; still far faster than a ~41.6us audio sample period.
  // ---------------------------------------------------------------------
  localparam int PRESCALE_W = 9; // one scan step every 2^9 = 512 pl_clk cycles (~5.12us @ ~100MHz)
  logic [PRESCALE_W-1:0] status_prescale;
  logic status_scan_tick;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) status_prescale <= '0;
    else        status_prescale <= status_prescale + 1'b1;
  end
  assign status_scan_tick = (status_prescale == '0);

  logic [8:0] status_scan_addr;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) status_scan_addr <= '0;
    else if (status_scan_tick) status_scan_addr <= (status_scan_addr == NUM_STATUS - 1) ? '0 : status_scan_addr + 1'b1;
  end
  assign status_bram_addrb = {21'd0, status_scan_addr, 2'b00}; // word index -> byte address

  always_comb begin
    case (status_scan_addr)
      SW_VERSION:            status_bram_dinb = VERSION_VALUE;
      SW_AUDIO_STATUS:       status_bram_dinb = audio_status_word;
      SW_ID_COMPLETED:       status_bram_dinb = id_completed;
      SW_LIVE_FAULTS:        status_bram_dinb = {28'd0, live_faults};
      SW_ADC_PEAK:           status_bram_dinb = {8'd0, adc_peak_q23};
      SW_DAC_PEAK:           status_bram_dinb = {8'd0, dac_peak_q23};
      SW_SHAT_READ_DATA:     status_bram_dinb = {{8{shat_read_data[23]}}, shat_read_data};
      SW_CAPTURE_DROP_COUNT: status_bram_dinb = capture_drop_count;
      SW_SCRATCH_ECHO:       status_bram_dinb = scratch_r;
      default:               status_bram_dinb = 32'd0;
    endcase
  end

endmodule
