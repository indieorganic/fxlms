`timescale 1ns/1ps
// KR260 FxLMS control/coefficient interface, take 2: a real AXI4-Lite
// register slave instead of the axi_bram_ctrl + BRAM round-robin scanner
// used in kr260_fxlms_regs_bridge.sv. See
// docs/kr260_axil_live_anc_port.md for the full rationale -- in short,
// the BRAM approach's STATUS_BRAM readback direction turned out to be
// unreliable on real hardware (a hardcoded constant word read back wrong
// most of the time under a tight polling loop), most likely because a
// free-running BRAM writer visiting every address every cycle can lock
// into a stable, aliased collision phase against a periodic PS-side
// reader on a true dual-port BRAM -- a class of bug that doesn't exist
// here at all, since every register is just a directly-addressed D-flop
// bank with no background scanning process of any kind.
//
// FSM skeleton (WRIDLE/WRDATA/WRRESP write, RDIDLE/RDDATA read) is kept
// from /data/m55/fpga_min/rtl/control_s_axi.sv, a Vitis-HLS-generated
// AXI4-Lite slave from a real, silicon-proven design -- simple, correct,
// one cycle per handshake phase. Everything downstream of that skeleton
// (the register map itself) is new, reusing kr260_fxlms_regs_bridge.sv's
// already-validated CW_*/SW_* field semantics unchanged.
//
// Real improvement over the BRAM version enabled by genuine AXI4-Lite
// semantics: a write-handshake completing on a specific address (w_hs &&
// waddr==ADDR) is a real, one-shot "a write just happened" pulse, so the
// doorbell/pulse actions (HEARTBEAT_COMMIT, COEF_COMMIT, COEF_ADDR
// reload, STATUS_CLEAR_COMMIT) no longer need the BRAM design's "software
// must write a fresh, distinct value or the doorbell silently doesn't
// fire" value-change-detection workaround -- any write at all now fires
// exactly once, including a repeated identical value.
module kr260_axil_regs #(
  parameter int unsigned PATH_ADDR_W = 10, // $clog2(750), matches anc_fxlms_24k_bram's PATH_LEN=750
  parameter logic [31:0] VERSION_VALUE = 32'h4658_4C31, // "FXL1" -- distinct from the BRAM design's "FXK1"
  parameter int C_S_AXI_ADDR_WIDTH = 8,
  parameter int C_S_AXI_DATA_WIDTH = 32
) (
  input  wire ACLK,
  input  wire ARESETN,

  input  wire [C_S_AXI_ADDR_WIDTH-1:0]   AWADDR,
  input  wire                            AWVALID,
  output wire                            AWREADY,
  input  wire [C_S_AXI_DATA_WIDTH-1:0]   WDATA,
  input  wire [C_S_AXI_DATA_WIDTH/8-1:0] WSTRB,
  input  wire                            WVALID,
  output wire                            WREADY,
  output wire [1:0]                      BRESP,
  output wire                            BVALID,
  input  wire                            BREADY,
  input  wire [C_S_AXI_ADDR_WIDTH-1:0]   ARADDR,
  input  wire                            ARVALID,
  output wire                            ARREADY,
  output wire [C_S_AXI_DATA_WIDTH-1:0]   RDATA,
  output wire [1:0]                      RRESP,
  output wire                            RVALID,
  input  wire                            RREADY,

  // Plain scalar config outputs, to the rest of kr260_axil_top.sv.
  output logic        dma_sw_reset,
  output logic        audio_enable,
  output logic        id_enable,
  output logic        audio_ch_swap,
  output logic        audio_ref_invert,
  output logic        audio_err_invert,
  output logic signed [23:0] output_gain_q23,
  output logic [31:0] ref_input_gain_q16,
  output logic [31:0] err_input_gain_q16,
  output logic         output_mute,
  output logic [7:0]   output_gain_ramp_step,
  output logic [23:0]  limiter_threshold_q23,
  output logic [31:0]  watchdog_cycles,
  output logic         heartbeat,
  output logic         record_source_raw,
  output logic         loopback_enable,
  output logic         loopback_error_select,

  // WAV DMA path (kr260_axil_dma_top.sv's Stage C addition): gated by
  // MODE==WAV (see below), not by AUDIO_ENABLE -- AUDIO_ENABLE stays the
  // single "shared I2S front end enabled" bit, unaffected. wav_fabric_reset
  // drives a SECOND, independent dma_reset_ctrl instance (not the shared
  // dma_sw_reset above) so resetting the WAV datapath mid-transfer can
  // never also blow away an in-flight ANC/Phase4 session, and vice versa.
  output logic         wav_replay_enable,
  output logic         wav_record_enable,
  output logic [31:0]  wav_record_frames,
  output logic         wav_fabric_reset,

  // Coefficient load (to fxlms_core_arbiter).
  output logic         load_shat,
  output logic [PATH_ADDR_W-1:0] shat_load_addr,
  output logic signed [23:0]     shat_load_data,
  output logic [PATH_ADDR_W-1:0] shat_read_addr,
  input  logic signed [23:0]     shat_read_data,

  // Phase 4 (digital closed-loop, see docs/kr260_axil_live_anc_port.md):
  // MODE selects which fxlms_core_arbiter bundle drives the shared core
  // (2'd2 = Phase 5 live, the reset default, so all existing behavior is
  // unchanged unless software opts in; 2'd1 = Phase 4). dplant_coef_* load
  // secondary_path_fir's own coefficients (local to the Phase 4 wrapper,
  // not shared-core state, same pattern as shat_load_*). p4_x_in/p4_d_in/
  // p4_sample_commit and p4_y_out/p4_e_out/p4_result_count/core_idle talk
  // to axil_phase4_bridge.sv, the register-driven stand-in for zu15mini's
  // axi_dma-fed AXI-stream delivery (this project has no DMA at all).
  // Widened 2->3 bits for kr260_axil_dma_top.sv's Stage C WAV mode
  // (3'd4) -- values 0-3 keep their exact original meaning/encoding.
  output logic [2:0]   mode,
  output logic         dplant_coef_load,
  output logic [PATH_ADDR_W-1:0] dplant_coef_load_addr,
  output logic signed [23:0]     dplant_coef_load_data,
  output logic signed [23:0]     p4_x_in,
  output logic signed [23:0]     p4_d_in,
  output logic         p4_sample_commit,
  input  logic signed [23:0]     p4_y_out,
  input  logic signed [23:0]     p4_e_out,
  input  logic [31:0]  p4_result_count,
  input  logic         core_idle,

  // Live status/fault inputs, all ACLK domain already.
  input  logic         busy, // gates ID_ENABLE writes, mirroring kr260_fxlms_regs_bridge.sv's busy gate
  input  logic         audio_clk_locked,
  input  logic         adc_fifo_overflow,
  input  logic         adc_fifo_underflow,
  input  logic         dac_fifo_overflow,
  input  logic         dac_fifo_underflow,
  input  logic         playback_fifo_overflow,
  input  logic         playback_fifo_underflow,
  input  logic         record_fifo_overflow,
  input  logic         record_fifo_underflow,
  input  logic [3:0]   live_faults,
  input  logic [23:0]  adc_peak_q23,
  input  logic [23:0]  dac_peak_q23,
  input  logic [31:0]  id_completed,
  input  logic [31:0]  capture_drop_count
);

  // ---------------------------------------------------------------------
  // CTRL word map (PS write, this module holds), byte offsets 0x00-0x3C.
  // ---------------------------------------------------------------------
  localparam int CW_SCRATCH             = 8'h00;
  localparam int CW_DMA_RESET           = 8'h04;
  localparam int CW_AUDIO_ENABLE        = 8'h08;
  localparam int CW_AUDIO_CTRL          = 8'h0C; // bit0 ch_swap, bit1 ref_invert, bit2 err_invert
  localparam int CW_OUTPUT_GAIN         = 8'h10; // signed [23:0]
  localparam int CW_OUTPUT_CTRL         = 8'h14; // bit0 mute, [15:8] ramp step
  localparam int CW_LIMITER_THRESHOLD   = 8'h18; // [23:0]
  localparam int CW_ID_ENABLE           = 8'h1C;
  localparam int CW_WATCHDOG_CYCLES     = 8'h20;
  localparam int CW_HEARTBEAT_COMMIT    = 8'h24; // doorbell: any write = 1 heartbeat pulse
  localparam int CW_COEF_ADDR           = 8'h28; // doorbell: any write (re)loads the active load-address counter
  localparam int CW_COEF_DATA           = 8'h2C; // plain: staged Q1.23 coefficient value
  localparam int CW_COEF_COMMIT         = 8'h30; // doorbell: any write commits COEF_DATA at the active address, then address++
  localparam int CW_SHAT_READ_ADDR      = 8'h34;
  localparam int CW_RECORD_SOURCE_RAW   = 8'h38;
  localparam int CW_STATUS_CLEAR_COMMIT = 8'h3C; // doorbell: any write clears sticky FIFO fault bits
  localparam int CW_LOOPBACK_CTRL       = 8'h64; // bit0 enable (direct ADC->DAC, bypasses the FxLMS core), bit1 error_select (0=ref/1=err channel)
  localparam int CW_MODE                = 8'h68; // [2:0]: 0=Phase3(unused), 1=Phase4, 2=FxLMS live (default), 3=idle, 4=WAV, 5=Aurras fixed FIR, 6=anc-engine (combined top only), 7=reserved
  localparam int CW_DPLANT_COEF_ADDR    = 8'h6C; // doorbell: any write (re)loads the digital-plant load-address counter
  localparam int CW_DPLANT_COEF_DATA    = 8'h70; // plain: staged Q1.23 digital-plant coefficient value
  localparam int CW_DPLANT_COEF_COMMIT  = 8'h74; // doorbell: any write commits DPLANT_COEF_DATA at the active address, then address++
  localparam int CW_P4_X_IN             = 8'h78; // plain: staged Q1.23 x[n] for the next Phase 4 sample
  localparam int CW_P4_D_IN             = 8'h7C; // plain: staged Q1.23 d[n] for the next Phase 4 sample
  localparam int CW_P4_SAMPLE_COMMIT    = 8'h80; // doorbell: any write submits staged x[n]/d[n] as one sample to axil_phase4_bridge.sv
  localparam int CW_WAV_CTRL            = 8'h94; // bit0 wav_replay_enable, bit1 wav_record_enable, bit2 wav_fabric_reset (kr260_axil_dma_top.sv)
  localparam int CW_REF_INPUT_GAIN      = 8'h98; // unsigned Q16.16, 0..16x, unity=0x10000
  localparam int CW_ERR_INPUT_GAIN      = 8'h9C; // unsigned Q16.16, 0..16x, unity=0x10000

  localparam int SW_RECORD_CAPS = 8'hA0; // "REC2": 256-frame packets, finite capture
  localparam int CW_RECORD_FRAMES = 8'hA4; // raw ADC stereo frames, 0 disables writes

  // ---------------------------------------------------------------------
  // STATUS word map (this module drives on read, PS read-only), byte
  // offsets 0x40-0x60. Kept in a separate range from CTRL rather than
  // aliased on top of it -- real AXI4-Lite gives independent read/write
  // address decode per transaction, so there's no need to share addresses
  // the way a single shared BRAM word space would have.
  // ---------------------------------------------------------------------
  localparam int SW_VERSION            = 8'h40;
  localparam int SW_AUDIO_STATUS       = 8'h44; // bit0 clk_locked (live), bits[4:1] sticky adc/dac ovf/udf, bits[8:5] sticky wav playback/record ovf/udf (kr260_axil_dma_top.sv)
  localparam int SW_ID_COMPLETED       = 8'h48;
  localparam int SW_LIVE_FAULTS        = 8'h4C;
  localparam int SW_ADC_PEAK           = 8'h50;
  localparam int SW_DAC_PEAK           = 8'h54;
  localparam int SW_SHAT_READ_DATA     = 8'h58;
  localparam int SW_CAPTURE_DROP_COUNT = 8'h5C;
  localparam int SW_SCRATCH_ECHO       = 8'h60; // loops CW_SCRATCH back -- trivial end-to-end sanity word
  localparam int SW_P4_Y_OUT           = 8'h84; // last completed Phase 4 sample's y[n]
  localparam int SW_P4_E_OUT           = 8'h88; // last completed Phase 4 sample's e[n]
  localparam int SW_P4_RESULT_COUNT    = 8'h8C; // increments once per completed Phase 4 sample -- poll target, same idiom as ID_COMPLETED
  localparam int SW_CORE_IDLE          = 8'h90; // bit0: shared FxLMS core idle (wait for this after DMA_RESET, same discipline used everywhere else)

  localparam ADDR_BITS = C_S_AXI_ADDR_WIDTH;
  localparam WRIDLE = 2'd0, WRDATA = 2'd1, WRRESP = 2'd2, WRRESET = 2'd3;
  localparam RDIDLE = 2'd0, RDDATA = 2'd1, RDRESET = 2'd2;

  logic [1:0] wstate, wnext;
  logic [ADDR_BITS-1:0] waddr;
  logic [31:0] wmask;
  logic aw_hs, w_hs;
  logic [1:0] rstate, rnext;
  logic [31:0] rdata;
  logic ar_hs;
  logic [ADDR_BITS-1:0] raddr;
  logic ARESET;
  assign ARESET = ~ARESETN;

  // ------------------------AXI write fsm----------------------------------
  assign AWREADY = (wstate == WRIDLE);
  assign WREADY  = (wstate == WRDATA);
  assign BRESP   = 2'b00; // OKAY
  assign BVALID  = (wstate == WRRESP);
  assign wmask   = {{8{WSTRB[3]}}, {8{WSTRB[2]}}, {8{WSTRB[1]}}, {8{WSTRB[0]}}};
  assign aw_hs   = AWVALID & AWREADY;
  assign w_hs    = WVALID & WREADY;

  always_ff @(posedge ACLK) begin
    if (ARESET) wstate <= WRRESET;
    else        wstate <= wnext;
  end

  always_comb begin
    case (wstate)
      WRIDLE:  wnext = AWVALID ? WRDATA : WRIDLE;
      WRDATA:  wnext = WVALID  ? WRRESP : WRDATA;
      WRRESP:  wnext = BREADY  ? WRIDLE : WRRESP;
      default: wnext = WRIDLE;
    endcase
  end

  always_ff @(posedge ACLK) begin
    if (aw_hs) waddr <= AWADDR[ADDR_BITS-1:0];
  end

  // ------------------------AXI read fsm------------------------------------
  logic [31:0] rdata_reg;
  assign ARREADY = (rstate == RDIDLE);
  assign RDATA   = rdata_reg;
  assign RRESP   = 2'b00; // OKAY
  assign RVALID  = (rstate == RDDATA);
  assign ar_hs   = ARVALID & ARREADY;
  assign raddr   = ARADDR[ADDR_BITS-1:0];

  always_ff @(posedge ACLK) begin
    if (ARESET) rstate <= RDRESET;
    else        rstate <= rnext;
  end

  always_comb begin
    case (rstate)
      RDIDLE:  rnext = ARVALID ? RDDATA : RDIDLE;
      RDDATA:  rnext = (RREADY & RVALID) ? RDIDLE : RDDATA;
      default: rnext = RDIDLE;
    endcase
  end

  always_ff @(posedge ACLK) begin
    if (ar_hs) rdata_reg <= rdata;
  end

  // ------------------------Register storage---------------------------------
  logic [31:0] scratch_r, dma_reset_r, audio_enable_r, audio_ctrl_r;
  logic [31:0] output_gain_r, output_ctrl_r, limiter_threshold_r;
  logic [31:0] id_enable_r, watchdog_cycles_r, coef_data_r, shat_read_addr_r, record_source_raw_r;
  logic [31:0] loopback_ctrl_r;
  logic [31:0] wav_ctrl_r;
  logic [31:0] ref_input_gain_r, err_input_gain_r;
  logic [PATH_ADDR_W-1:0] active_coef_addr;
  logic status_clear_pulse;
  logic load_shat_r;
  logic [PATH_ADDR_W-1:0] shat_load_addr_r;
  logic signed [23:0] shat_load_data_r;
  logic [2:0] mode_r;
  logic [31:0] dplant_coef_data_r;
  logic [PATH_ADDR_W-1:0] active_dplant_coef_addr;
  logic dplant_coef_load_r;
  logic [PATH_ADDR_W-1:0] dplant_coef_load_addr_r;
  logic signed [23:0] dplant_coef_load_data_r;
  logic [31:0] p4_x_in_r, p4_d_in_r;
  logic p4_sample_commit_r;

  always_ff @(posedge ACLK) begin
    if (ARESET) begin
      scratch_r <= '0; dma_reset_r <= '0; audio_enable_r <= '0; audio_ctrl_r <= '0;
      output_gain_r <= '0;
      output_ctrl_r <= 32'h0000_0001; // mute=1 out of reset
      limiter_threshold_r <= 32'h00FF_FFFF;
      id_enable_r <= '0; watchdog_cycles_r <= '0; coef_data_r <= '0;
      shat_read_addr_r <= '0; record_source_raw_r <= '0;
      loopback_ctrl_r <= '0; // loopback disabled out of reset
      wav_record_frames <= 0;
      wav_ctrl_r <= '0; // WAV replay/record disabled out of reset
      ref_input_gain_r <= 32'h0001_0000;
      err_input_gain_r <= 32'h0001_0000;
      active_coef_addr <= '0;
      status_clear_pulse <= 1'b0; load_shat_r <= 1'b0; heartbeat <= 1'b0;
      shat_load_addr_r <= '0; shat_load_data_r <= '0;
      mode_r <= 3'd2; // Phase 5 live out of reset -- existing behavior unchanged unless software opts into Phase 4
      dplant_coef_data_r <= '0; active_dplant_coef_addr <= '0;
      dplant_coef_load_r <= 1'b0; dplant_coef_load_addr_r <= '0; dplant_coef_load_data_r <= '0;
      p4_x_in_r <= '0; p4_d_in_r <= '0; p4_sample_commit_r <= 1'b0;
    end else begin
      // One-cycle-pulse outputs default low each cycle, set below on a
      // genuine write-handshake to the relevant address.
      status_clear_pulse <= 1'b0;
      load_shat_r         <= 1'b0;
      heartbeat            <= 1'b0;
      dplant_coef_load_r  <= 1'b0;
      p4_sample_commit_r  <= 1'b0;

      if (w_hs && WSTRB[0]) begin
        case (waddr)
          CW_SCRATCH:           scratch_r <= WDATA;
          CW_DMA_RESET:         dma_reset_r <= WDATA;
          CW_AUDIO_ENABLE:      audio_enable_r <= WDATA;
          CW_AUDIO_CTRL:        audio_ctrl_r <= WDATA;
          CW_OUTPUT_GAIN:       output_gain_r <= WDATA;
          CW_OUTPUT_CTRL:       output_ctrl_r <= WDATA;
          CW_LIMITER_THRESHOLD: limiter_threshold_r <= WDATA;
          // Only accept a new ID_ENABLE while the core isn't mid-session,
          // mirroring kr260_fxlms_regs_bridge.sv's own busy gate.
          CW_ID_ENABLE:         if (!busy) id_enable_r <= WDATA;
          CW_WATCHDOG_CYCLES:   watchdog_cycles_r <= WDATA;
          CW_COEF_DATA:         coef_data_r <= WDATA;
          CW_SHAT_READ_ADDR:    shat_read_addr_r <= WDATA;
          CW_RECORD_SOURCE_RAW: record_source_raw_r <= WDATA;
          CW_LOOPBACK_CTRL:     loopback_ctrl_r <= WDATA;
          CW_MODE:              mode_r <= WDATA[2:0];
          CW_DPLANT_COEF_DATA:  dplant_coef_data_r <= WDATA;
          CW_P4_X_IN:           p4_x_in_r <= WDATA;
          CW_P4_D_IN:           p4_d_in_r <= WDATA;
          CW_WAV_CTRL:          wav_ctrl_r <= WDATA;
          CW_RECORD_FRAMES:     if (!wav_ctrl_r[1]) wav_record_frames <= WDATA;
          CW_REF_INPUT_GAIN:    ref_input_gain_r <= WDATA > 32'h0010_0000 ? 32'h0010_0000 : WDATA;
          CW_ERR_INPUT_GAIN:    err_input_gain_r <= WDATA > 32'h0010_0000 ? 32'h0010_0000 : WDATA;

          // Doorbells: a genuine AXI4-Lite write-handshake IS the "new
          // event" signal -- no value-change tracking needed (unlike the
          // BRAM design's necessary workaround for its lack of a native
          // write-pulse).
          CW_HEARTBEAT_COMMIT: heartbeat <= 1'b1;
          CW_COEF_ADDR:        active_coef_addr <= WDATA[PATH_ADDR_W-1:0];
          CW_COEF_COMMIT: begin
            load_shat_r      <= 1'b1;
            shat_load_addr_r <= active_coef_addr;
            shat_load_data_r <= coef_data_r[23:0];
            active_coef_addr <= active_coef_addr + 1'b1;
          end
          CW_DPLANT_COEF_ADDR:   active_dplant_coef_addr <= WDATA[PATH_ADDR_W-1:0];
          CW_DPLANT_COEF_COMMIT: begin
            dplant_coef_load_r      <= 1'b1;
            dplant_coef_load_addr_r <= active_dplant_coef_addr;
            dplant_coef_load_data_r <= dplant_coef_data_r[23:0];
            active_dplant_coef_addr <= active_dplant_coef_addr + 1'b1;
          end
          CW_P4_SAMPLE_COMMIT: p4_sample_commit_r <= 1'b1;
          CW_STATUS_CLEAR_COMMIT: status_clear_pulse <= 1'b1;
          default: ;
        endcase
      end
    end
  end

  assign dma_sw_reset          = dma_reset_r[0];
  assign audio_enable          = audio_enable_r[0];
  assign id_enable             = id_enable_r[0];
  assign audio_ch_swap         = audio_ctrl_r[0];
  assign audio_ref_invert      = audio_ctrl_r[1];
  assign audio_err_invert      = audio_ctrl_r[2];
  assign output_gain_q23       = output_gain_r[23:0];
  assign ref_input_gain_q16    = ref_input_gain_r;
  assign err_input_gain_q16    = err_input_gain_r;
  assign output_mute           = output_ctrl_r[0];
  assign output_gain_ramp_step = output_ctrl_r[15:8];
  assign limiter_threshold_q23 = limiter_threshold_r[23:0];
  assign watchdog_cycles       = watchdog_cycles_r;
  assign record_source_raw     = record_source_raw_r[0];
  assign loopback_enable       = loopback_ctrl_r[0];
  assign loopback_error_select = loopback_ctrl_r[1];
  assign wav_replay_enable     = wav_ctrl_r[0];
  assign wav_record_enable     = wav_ctrl_r[1];
  assign wav_fabric_reset      = wav_ctrl_r[2];
  assign shat_read_addr        = shat_read_addr_r[PATH_ADDR_W-1:0];
  assign load_shat             = load_shat_r;
  assign shat_load_addr        = shat_load_addr_r;
  assign shat_load_data        = shat_load_data_r;
  assign mode                  = mode_r;
  assign dplant_coef_load      = dplant_coef_load_r;
  assign dplant_coef_load_addr = dplant_coef_load_addr_r;
  assign dplant_coef_load_data = dplant_coef_load_data_r;
  assign p4_x_in                = p4_x_in_r[23:0];
  assign p4_d_in                = p4_d_in_r[23:0];
  assign p4_sample_commit       = p4_sample_commit_r;

  // ---------------------------------------------------------------------
  // Sticky FIFO fault bits, cleared only by an explicit STATUS_CLEAR_COMMIT
  // doorbell -- mirrors kr260_fxlms_regs_bridge.sv's AUDIO_STATUS convention.
  // ---------------------------------------------------------------------
  logic adc_ovf_sticky, adc_udf_sticky, dac_ovf_sticky, dac_udf_sticky;
  logic playback_ovf_sticky, playback_udf_sticky, record_ovf_sticky, record_udf_sticky;
  always_ff @(posedge ACLK) begin
    if (ARESET) begin
      adc_ovf_sticky <= 1'b0; adc_udf_sticky <= 1'b0;
      dac_ovf_sticky <= 1'b0; dac_udf_sticky <= 1'b0;
      playback_ovf_sticky <= 1'b0; playback_udf_sticky <= 1'b0;
      record_ovf_sticky <= 1'b0; record_udf_sticky <= 1'b0;
    end else begin
      if (status_clear_pulse) begin
        adc_ovf_sticky <= 1'b0; adc_udf_sticky <= 1'b0;
        dac_ovf_sticky <= 1'b0; dac_udf_sticky <= 1'b0;
        playback_ovf_sticky <= 1'b0; playback_udf_sticky <= 1'b0;
        record_ovf_sticky <= 1'b0; record_udf_sticky <= 1'b0;
      end
      if (adc_fifo_overflow)  adc_ovf_sticky <= 1'b1;
      if (adc_fifo_underflow) adc_udf_sticky <= 1'b1;
      if (dac_fifo_overflow)  dac_ovf_sticky <= 1'b1;
      if (dac_fifo_underflow) dac_udf_sticky <= 1'b1;
      if (playback_fifo_overflow)  playback_ovf_sticky <= 1'b1;
      if (playback_fifo_underflow) playback_udf_sticky <= 1'b1;
      if (record_fifo_overflow)    record_ovf_sticky <= 1'b1;
      if (record_fifo_underflow)   record_udf_sticky <= 1'b1;
    end
  end
  wire [31:0] audio_status_word = {23'd0,
                                    record_udf_sticky, record_ovf_sticky, playback_udf_sticky, playback_ovf_sticky,
                                    dac_udf_sticky, dac_ovf_sticky, adc_udf_sticky, adc_ovf_sticky, audio_clk_locked};

  // ---------------------------------------------------------------------
  // STATUS read mux: plain combinational decode, no background scanning
  // process of any kind -- the class of bug this whole redesign exists to
  // avoid simply doesn't apply here, since every STATUS word is read
  // directly from its live source signal at the moment of the AXI read
  // transaction, not shadowed through an intermediate memory.
  // ---------------------------------------------------------------------
  always_comb begin
    rdata = 32'h0;
    case (raddr)
      CW_SCRATCH:             rdata = scratch_r;
      CW_DMA_RESET:           rdata = dma_reset_r;
      CW_AUDIO_ENABLE:        rdata = audio_enable_r;
      CW_AUDIO_CTRL:          rdata = audio_ctrl_r;
      CW_OUTPUT_GAIN:         rdata = output_gain_r;
      CW_OUTPUT_CTRL:         rdata = output_ctrl_r;
      CW_LIMITER_THRESHOLD:   rdata = limiter_threshold_r;
      CW_ID_ENABLE:           rdata = id_enable_r;
      CW_WATCHDOG_CYCLES:     rdata = watchdog_cycles_r;
      CW_COEF_ADDR:           rdata = {{(32-PATH_ADDR_W){1'b0}}, active_coef_addr};
      CW_COEF_DATA:           rdata = coef_data_r;
      CW_SHAT_READ_ADDR:      rdata = shat_read_addr_r;
      CW_RECORD_SOURCE_RAW:   rdata = record_source_raw_r;
      CW_LOOPBACK_CTRL:       rdata = loopback_ctrl_r;
      CW_MODE:                rdata = {29'd0, mode_r};
      CW_DPLANT_COEF_ADDR:    rdata = {{(32-PATH_ADDR_W){1'b0}}, active_dplant_coef_addr};
      CW_DPLANT_COEF_DATA:    rdata = dplant_coef_data_r;
      CW_P4_X_IN:             rdata = p4_x_in_r;
      CW_P4_D_IN:             rdata = p4_d_in_r;
      CW_WAV_CTRL:            rdata = wav_ctrl_r;
      SW_RECORD_CAPS:         rdata = 32'h5245_4332;
      CW_RECORD_FRAMES:       rdata = wav_record_frames;
      CW_REF_INPUT_GAIN:      rdata = ref_input_gain_r;
      CW_ERR_INPUT_GAIN:      rdata = err_input_gain_r;

      SW_VERSION:             rdata = VERSION_VALUE;
      SW_AUDIO_STATUS:        rdata = audio_status_word;
      SW_ID_COMPLETED:        rdata = id_completed;
      SW_LIVE_FAULTS:         rdata = {28'd0, live_faults};
      SW_ADC_PEAK:            rdata = {8'd0, adc_peak_q23};
      SW_DAC_PEAK:            rdata = {8'd0, dac_peak_q23};
      SW_SHAT_READ_DATA:      rdata = {{8{shat_read_data[23]}}, shat_read_data};
      SW_CAPTURE_DROP_COUNT:  rdata = capture_drop_count;
      SW_SCRATCH_ECHO:        rdata = scratch_r;
      SW_P4_Y_OUT:            rdata = {{8{p4_y_out[23]}}, p4_y_out};
      SW_P4_E_OUT:            rdata = {{8{p4_e_out[23]}}, p4_e_out};
      SW_P4_RESULT_COUNT:     rdata = p4_result_count;
      SW_CORE_IDLE:           rdata = {31'd0, core_idle};
      default:                rdata = 32'h0;
    endcase
  end

endmodule
