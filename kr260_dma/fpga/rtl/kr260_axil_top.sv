`timescale 1ns/1ps
// KR260 live FxLMS active-noise-cancellation top level, on the AXI4-Lite
// control interface (kr260_axil_regs.sv, packaged inside the kria_axil_kit
// BD -- see docs/kr260_axil_live_anc_port.md) instead of kr260_fxlms's
// axi_bram_ctrl + BRAM round-robin scanner. This replaces kr260_fxlms_top.sv
// as the live-ANC design: the BRAM design's STATUS_BRAM readback direction
// was unreliable on real hardware (a hardcoded constant word read back
// wrong most of the time under a tight polling loop); this AXI4-Lite
// interface has no background scanning process of any kind and was
// verified reliable on real hardware (Stage A: 200,000/200,000 correct
// reads under the identical stress test).
//
// The audio datapath itself (I2S RX -> arbiter -> live core -> output
// stage -> I2S TX) is otherwise unchanged from kr260_fxlms_top.sv --
// same RTL, reused verbatim, same wiring. Only the control-interface
// instantiation differs: kria_axil_kit's BD wrapper exposes the register
// module's ~25 control/status signals directly as flat ports (they're
// packaged inside the BD, see expose_axil_regs_ports.tcl), instead of a
// separate kr260_fxlms_regs_bridge.sv module bridging a pair of BRAM
// native ports.
module kr260_axil_top (
  // External 25MHz oscillator, pin C3 -- same audio MMCM reference already
  // established and proven in kr260_top.sv / kr260_fxlms_top.sv.
  input  wire clk_25m,

  output wire fan_en_b,

  // Pmod I2S2 on PMOD1, identical wiring to kr260_top.sv / kr260_fxlms_top.sv.
  output wire i2s_dac_mclk,
  output wire i2s_dac_lrclk,
  output wire i2s_dac_bclk,
  output wire i2s_dac_sdata,

  output wire i2s_adc_mclk,
  output wire i2s_adc_lrclk,
  output wire i2s_adc_bclk,
  input  wire i2s_adc_sdata
);
  wire pl_clk, pl_resetn;

  //-------------------------------------------------------------------------
  // Control/coefficient interface: kr260_axil_regs.sv lives inside the BD
  // (kria_axil_kit), reached from the PS via M_AXI_HPM0_LPD + an
  // axi_interconnect (see extend_bd_axil.tcl / integrate_axil_regs.tcl).
  // Its ~25 control/status ports are exposed flat at the BD boundary
  // (expose_axil_regs_ports.tcl) -- wired here exactly like
  // kr260_fxlms_top.sv wired the equivalent kr260_fxlms_regs_bridge.sv
  // instance.
  //-------------------------------------------------------------------------
  wire dma_sw_reset, audio_enable, id_enable;
  wire audio_ch_swap, audio_ref_invert, audio_err_invert;
  wire signed [23:0] output_gain_q23;
  wire output_mute;
  wire [7:0] output_gain_ramp_step;
  wire [23:0] limiter_threshold_q23;
  wire [31:0] watchdog_cycles;
  wire heartbeat, record_source_raw;
  wire loopback_enable, loopback_error_select;
  wire load_shat;
  wire [9:0] shat_load_addr, shat_read_addr;
  wire signed [23:0] shat_load_data;
  wire signed [23:0] shat_read_data;
  wire busy;
  wire audio_clk_locked_pl;
  wire adc_fifo_overflow, adc_fifo_underflow, dac_fifo_overflow, dac_fifo_underflow;
  wire [3:0] live_faults;
  wire [23:0] adc_peak_q23, dac_peak_q23;
  wire [31:0] id_completed, capture_drop_count;

  // Phase 4 (digital closed-loop, docs/kr260_axil_live_anc_port.md) --
  // MODE selects which fxlms_core_arbiter bundle drives the shared core.
  // Reset default is Phase 5 live (2'd2), so all existing behavior is
  // unchanged unless software opts in.
  wire [1:0] mode;
  wire dplant_coef_load;
  wire [9:0] dplant_coef_load_addr;
  wire signed [23:0] dplant_coef_load_data;
  wire signed [23:0] p4_x_in, p4_d_in;
  wire p4_sample_commit;
  wire signed [23:0] p4_y_out, p4_e_out;
  wire [31:0] p4_result_count;
  // core_idle itself is declared below with the arbiter's other broadcast
  // outputs (core_id_done etc.) and reused here -- same signal, exposed
  // to the register module for the same while(!idle) wait discipline this
  // whole project already uses everywhere else before touching a
  // freshly-reset core.

  kria_axil_kit bd_i (
    .M00_ACLK_0    (pl_clk),
    .M00_ARESETN_0 (pl_resetn),
    .fan_en_b (fan_en_b),
    .pl_clk   (pl_clk),
    .pl_resetn(pl_resetn),
    .dma_sw_reset(dma_sw_reset), .audio_enable(audio_enable), .id_enable(id_enable),
    .audio_ch_swap(audio_ch_swap), .audio_ref_invert(audio_ref_invert), .audio_err_invert(audio_err_invert),
    .output_gain_q23(output_gain_q23), .output_mute(output_mute),
    .output_gain_ramp_step(output_gain_ramp_step), .limiter_threshold_q23(limiter_threshold_q23),
    .watchdog_cycles(watchdog_cycles), .heartbeat(heartbeat), .record_source_raw(record_source_raw),
    .loopback_enable(loopback_enable), .loopback_error_select(loopback_error_select),
    .load_shat(load_shat), .shat_load_addr(shat_load_addr), .shat_load_data(shat_load_data),
    .shat_read_addr(shat_read_addr), .shat_read_data(shat_read_data),
    .busy(busy), .audio_clk_locked(audio_clk_locked_pl),
    .adc_fifo_overflow(adc_fifo_overflow), .adc_fifo_underflow(adc_fifo_underflow),
    .dac_fifo_overflow(dac_fifo_overflow), .dac_fifo_underflow(dac_fifo_underflow),
    .live_faults(live_faults), .adc_peak_q23(adc_peak_q23), .dac_peak_q23(dac_peak_q23),
    .id_completed(id_completed), .capture_drop_count(capture_drop_count),
    .mode(mode),
    .dplant_coef_load(dplant_coef_load), .dplant_coef_load_addr(dplant_coef_load_addr),
    .dplant_coef_load_data(dplant_coef_load_data),
    .p4_x_in(p4_x_in), .p4_d_in(p4_d_in), .p4_sample_commit(p4_sample_commit),
    .p4_y_out(p4_y_out), .p4_e_out(p4_e_out), .p4_result_count(p4_result_count),
    .core_idle(core_idle)
  );

  // dma_sw_reset only resets this design's own fabric logic (dma_resetn
  // below), not the AXI-Lite control path itself -- same convention
  // kr260_top.sv/kr260_fxlms_top.sv already use for their DMA_RESET bit.
  wire dma_resetn;
  dma_reset_ctrl dma_reset_ctrl_i (
    .clk(pl_clk), .base_resetn(pl_resetn),
    .reset_btn_n(1'b1), .sw_reset(dma_sw_reset),
    .dma_resetn(dma_resetn)
  );

  //-------------------------------------------------------------------------
  // Audio clock domain -- identical MMCM/reset-sync structure to
  // kr260_top.sv/kr260_fxlms_top.sv (already proven on this board):
  // audio_clk (~24.576MHz, RX/live-core rate) and audio_clk_tx
  // (~49.152MHz, TX rate), exact 2:1 ratio.
  //-------------------------------------------------------------------------
  wire audio_clk, audio_clk_tx, audio_mmcm_locked;
  clk_wiz_audio clk_wiz_audio_inst (
    .audio_clk(audio_clk), .audio_clk_tx(audio_clk_tx),
    .resetn(pl_resetn), .locked(audio_mmcm_locked), .clk_in1(clk_25m)
  );

  logic audio_rst_n_sync1, audio_rst_n_sync2;
  always_ff @(posedge audio_clk or negedge dma_resetn) begin
    if (!dma_resetn) begin
      audio_rst_n_sync1 <= 1'b0; audio_rst_n_sync2 <= 1'b0;
    end else begin
      audio_rst_n_sync1 <= 1'b1; audio_rst_n_sync2 <= audio_rst_n_sync1;
    end
  end
  wire audio_rst_n = audio_rst_n_sync2;

  logic audio_enable_sync1, audio_enable_sync2;
  always_ff @(posedge audio_clk or negedge audio_rst_n) begin
    if (!audio_rst_n) begin
      audio_enable_sync1 <= 1'b0; audio_enable_sync2 <= 1'b0;
    end else begin
      audio_enable_sync1 <= audio_enable; audio_enable_sync2 <= audio_enable_sync1;
    end
  end
  wire audio_active_rst_n = audio_rst_n && audio_enable_sync2;

  logic audio_rst_n_tx_sync1, audio_rst_n_tx_sync2;
  always_ff @(posedge audio_clk_tx or negedge dma_resetn) begin
    if (!dma_resetn) begin
      audio_rst_n_tx_sync1 <= 1'b0; audio_rst_n_tx_sync2 <= 1'b0;
    end else begin
      audio_rst_n_tx_sync1 <= 1'b1; audio_rst_n_tx_sync2 <= audio_rst_n_tx_sync1;
    end
  end
  wire audio_rst_n_tx = audio_rst_n_tx_sync2;

  logic audio_enable_tx_sync1, audio_enable_tx_sync2;
  always_ff @(posedge audio_clk_tx or negedge audio_rst_n_tx) begin
    if (!audio_rst_n_tx) begin
      audio_enable_tx_sync1 <= 1'b0; audio_enable_tx_sync2 <= 1'b0;
    end else begin
      audio_enable_tx_sync1 <= audio_enable; audio_enable_tx_sync2 <= audio_enable_tx_sync1;
    end
  end
  wire audio_active_rst_n_tx = audio_rst_n_tx && audio_enable_tx_sync2;

  wire mclk, bclk, lrclk, bclk_rise_en, bclk_fall_en;
  wire [4:0] bit_pos;
  audio_clk_gen audio_clk_gen_rx (
    .audio_clk(audio_clk), .audio_rst_n(audio_active_rst_n),
    .mclk(mclk), .bclk(bclk), .lrclk(lrclk),
    .bclk_rise_en(bclk_rise_en), .bclk_fall_en(bclk_fall_en), .bit_pos(bit_pos)
  );

  wire mclk_tx, bclk_tx, lrclk_tx, bclk_rise_en_tx, bclk_fall_en_tx;
  wire [4:0] bit_pos_tx;
  audio_clk_gen audio_clk_gen_tx (
    .audio_clk(audio_clk_tx), .audio_rst_n(audio_active_rst_n_tx),
    .mclk(mclk_tx), .bclk(bclk_tx), .lrclk(lrclk_tx),
    .bclk_rise_en(bclk_rise_en_tx), .bclk_fall_en(bclk_fall_en_tx), .bit_pos(bit_pos_tx)
  );

  logic audio_clk_locked_sync1, audio_clk_locked_sync2;
  always_ff @(posedge pl_clk or negedge dma_resetn) begin
    if (!dma_resetn) begin
      audio_clk_locked_sync1 <= 1'b0; audio_clk_locked_sync2 <= 1'b0;
    end else begin
      audio_clk_locked_sync1 <= audio_mmcm_locked; audio_clk_locked_sync2 <= audio_clk_locked_sync1;
    end
  end
  assign audio_clk_locked_pl = audio_clk_locked_sync2;

  //-------------------------------------------------------------------------
  // I2S RX, with the same channel-swap/sign-invert correction zu15mini's
  // fpga_top.sv applies ahead of the FxLMS wrapper (per-cable-wiring
  // correction, not part of the bit-exact FxLMS datapath).
  //-------------------------------------------------------------------------
  wire signed [23:0] adc_left_q23, adc_right_q23;
  wire adc_frame_valid;
  i2s_rx #(.DW(24)) i2s_rx_i (
    .audio_clk(audio_clk), .audio_rst_n(audio_active_rst_n),
    .lrclk(lrclk), .bclk_rise_en(bclk_rise_en), .bit_pos(bit_pos),
    .sdata(i2s_adc_sdata),
    .adc_left_q23(adc_left_q23), .adc_right_q23(adc_right_q23), .frame_valid(adc_frame_valid)
  );

  wire signed [23:0] adc_ref_raw = audio_ch_swap ? adc_right_q23 : adc_left_q23;
  wire signed [23:0] adc_err_raw = audio_ch_swap ? adc_left_q23  : adc_right_q23;
  wire signed [23:0] adc_ref_q23 = audio_ref_invert ? -adc_ref_raw : adc_ref_raw;
  wire signed [23:0] adc_err_q23 = audio_err_invert ? -adc_err_raw : adc_err_raw;

  //-------------------------------------------------------------------------
  // Shared FxLMS core via the byte-for-byte-unmodified zu15mini
  // fxlms_core_arbiter.sv -- see kr260_fxlms_top.sv's header comment for
  // why it's kept at its original full port list rather than trimmed.
  //-------------------------------------------------------------------------
  wire core_sample_tick, core_start_anc;
  wire signed [23:0] core_x_in, core_err_in;
  wire core_err_valid;
  wire core_start_id;
  wire signed [23:0] core_probe_in, core_mic_in;
  wire core_idle, core_id_done;
  wire signed [23:0] core_y_out;
  wire core_y_valid;

  // Phase 4 (digital closed-loop) bundle -- driven by fxlms_closed_loop_stream
  // below when MODE selects it; harmless (arbiter simply won't route them to
  // the core) when MODE selects Phase 5 instead.
  wire p4_sample_tick_w, p4_start_anc_w;
  wire signed [23:0] p4_x_in_w, p4_err_in_w;
  wire p4_err_valid_w;

  fxlms_core_arbiter #(.DW(24), .PATH_LEN(750), .CTRL_LEN(1050)) core_arb_i (
    .clk(pl_clk), .rst_n(dma_resetn), .mode(mode),
    .load_shat(load_shat), .shat_load_addr(shat_load_addr), .shat_load_data(shat_load_data),
    .p3_sample_tick(1'b0), .p4_sample_tick(p4_sample_tick_w), .p5_sample_tick(core_sample_tick),
    .p3_start_anc(1'b0), .p4_start_anc(p4_start_anc_w), .p5_start_anc(core_start_anc),
    .p3_x_in('0), .p4_x_in(p4_x_in_w), .p5_x_in(core_x_in),
    .p3_err_in('0), .p4_err_in(p4_err_in_w), .p5_err_in(core_err_in),
    .p3_err_valid(1'b1), .p4_err_valid(p4_err_valid_w), .p5_err_valid(core_err_valid),
    .p5_start_id(core_start_id), .p5_probe_in(core_probe_in), .p5_mic_in(core_mic_in),
    .shat_read_addr(shat_read_addr), .shat_read_data(shat_read_data), .id_done(core_id_done),
    .idle(core_idle), .y_out(core_y_out), .y_valid(core_y_valid)
  );

  //-------------------------------------------------------------------------
  // Phase 4: digital closed loop. fxlms_closed_loop_stream.sv and
  // secondary_path_fir.sv reused unmodified from zu15mini; the AXI-stream
  // front end that zu15mini feeds from axi_dma is instead driven by
  // axil_phase4_bridge.sv, a register-triggered single-beat adapter (this
  // project has no DMA at all -- Phase 4 doesn't need real-time delivery
  // anyway, only Phase 5's live path is I2S-clocked). enable is MODE-gated
  // so it's inert whenever Phase 5 (or anything else) is selected instead.
  //-------------------------------------------------------------------------
  wire [63:0] p4_s_tdata, p4_m_tdata;
  wire p4_s_tvalid, p4_s_tready, p4_m_tvalid, p4_m_tready;

  fxlms_closed_loop_stream #(.DW(24), .PATH_LEN(750), .CTRL_LEN(1050), .S_LEN(750)) phase4_i (
    .clk(pl_clk), .rst_n(dma_resetn), .enable(mode == 2'd1),
    .s_tdata(p4_s_tdata), .s_tkeep(8'hFF), .s_tlast(1'b1),
    .s_tvalid(p4_s_tvalid), .s_tready(p4_s_tready),
    .m_tdata(p4_m_tdata), .m_tkeep(), .m_tlast(), .m_tvalid(p4_m_tvalid), .m_tready(p4_m_tready),
    .busy(), .sample_valid(),
    .dplant_coef_load(dplant_coef_load), .dplant_coef_load_addr(dplant_coef_load_addr),
    .dplant_coef_load_data(dplant_coef_load_data),
    .core_sample_tick(p4_sample_tick_w), .core_start_anc(p4_start_anc_w),
    .core_x_in(p4_x_in_w), .core_err_in(p4_err_in_w), .core_err_valid(p4_err_valid_w),
    .core_idle(core_idle), .core_y_out(core_y_out), .core_y_valid(core_y_valid)
  );

  axil_phase4_bridge #(.DW(24)) phase4_bridge_i (
    .clk(pl_clk), .rst_n(dma_resetn),
    .x_in(p4_x_in), .d_in(p4_d_in), .sample_commit(p4_sample_commit),
    .y_out(p4_y_out), .e_out(p4_e_out), .result_count(p4_result_count),
    .s_tdata(p4_s_tdata), .s_tvalid(p4_s_tvalid), .s_tready(p4_s_tready),
    .m_tdata(p4_m_tdata), .m_tvalid(p4_m_tvalid), .m_tready(p4_m_tready)
  );

  //-------------------------------------------------------------------------
  // Live I2S closed loop. No DMA in this milestone: the recording tap is
  // simply never read (m_tready tied high so it can never apply
  // backpressure to the live audio path, per fxlms_live_stream.sv's own
  // single-entry-register/drop-and-count design for exactly this case).
  //-------------------------------------------------------------------------
  wire signed [23:0] y_out_audio;
  wire y_out_audio_valid;
  wire [63:0] rec_tdata; wire [7:0] rec_tkeep; wire rec_tlast, rec_tvalid;

  fxlms_live_stream #(.DW(24), .PATH_LEN(750), .CTRL_LEN(1050)) live_i (
    // MODE-gated (matching zu15mini's own replay_enable && (mode==2'd2)
    // pattern): required now that MODE is genuinely switchable, so this
    // wrapper doesn't misinterpret the shared core's Phase-4 activity as
    // its own live-ANC result while Phase 4 is selected. Harmless/
    // redundant while MODE stayed hardwired to Phase 5, which is why it
    // was previously omitted.
    .clk(pl_clk), .rst_n(dma_resetn), .enable(audio_enable && (mode == 2'd2)),
    .audio_clk(audio_clk), .audio_rst_n(audio_active_rst_n),
    .adc_left_q23(adc_ref_q23), .adc_right_q23(adc_err_q23), .adc_frame_valid(adc_frame_valid),
    .y_out_audio(y_out_audio), .y_out_audio_valid(y_out_audio_valid),
    .m_tdata(rec_tdata), .m_tkeep(rec_tkeep), .m_tlast(rec_tlast),
    .m_tvalid(rec_tvalid), .m_tready(1'b1),
    .capture_drop_count(capture_drop_count),
    .busy(busy), .sample_valid(),
    .adc_fifo_overflow(adc_fifo_overflow), .adc_fifo_underflow(adc_fifo_underflow),
    .dac_fifo_overflow(dac_fifo_overflow), .dac_fifo_underflow(dac_fifo_underflow),
    .id_enable(id_enable), .record_source_raw(record_source_raw),
    .core_id_done(core_id_done), .core_start_id(core_start_id),
    .core_probe_in(core_probe_in), .core_mic_in(core_mic_in), .id_completed(id_completed),
    .core_sample_tick(core_sample_tick), .core_start_anc(core_start_anc),
    .core_x_in(core_x_in), .core_err_in(core_err_in), .core_err_valid(core_err_valid),
    .core_idle(core_idle), .core_y_out(core_y_out), .core_y_valid(core_y_valid)
  );

  //-------------------------------------------------------------------------
  // Output stage (gain/ramp/limiter/mute) + fault monitor, then upsample
  // to the TX domain exactly like kr260_top.sv's playback path.
  //-------------------------------------------------------------------------
  wire live_enabled = audio_enable;

  logic adc_frame_pulse_sync1, adc_frame_pulse_sync2, adc_frame_previous;
  always_ff @(posedge pl_clk or negedge dma_resetn) begin
    if (!dma_resetn) begin
      adc_frame_pulse_sync1 <= 1'b0; adc_frame_pulse_sync2 <= 1'b0; adc_frame_previous <= 1'b0;
    end else begin
      adc_frame_pulse_sync1 <= adc_frame_valid; adc_frame_pulse_sync2 <= adc_frame_pulse_sync1;
      adc_frame_previous <= adc_frame_pulse_sync2;
    end
  end
  wire adc_frame_pulse = adc_frame_pulse_sync2 && !adc_frame_previous;

  logic fault_a1, fault_a2;
  audio_fault_monitor live_fault_monitor_i (
    .clk(pl_clk), .rst_n(dma_resetn), .enable(live_enabled), .clock_locked(audio_clk_locked_pl),
    .frame_pulse(adc_frame_pulse), .sample_tick(core_sample_tick), .core_idle(core_idle),
    .fifo_fault(adc_fifo_overflow || adc_fifo_underflow || dac_fifo_overflow || dac_fifo_underflow),
    .watchdog_cycles(watchdog_cycles), .heartbeat(heartbeat), .faults(live_faults)
  );
  always_ff @(posedge audio_clk or negedge audio_rst_n) begin
    if (!audio_rst_n) begin fault_a1 <= 1'b1; fault_a2 <= 1'b1; end
    else begin fault_a1 <= !live_enabled || (|live_faults); fault_a2 <= fault_a1; end
  end

  logic signed [23:0] output_gain_q23_a1, output_gain_q23_a2;
  logic output_mute_a1, output_mute_a2;
  logic [7:0] output_gain_ramp_step_a1, output_gain_ramp_step_a2;
  logic [23:0] limiter_threshold_q23_a1, limiter_threshold_q23_a2;
  logic loopback_enable_a1, loopback_enable_a2;
  logic loopback_error_select_a1, loopback_error_select_a2;
  always_ff @(posedge audio_clk or negedge audio_rst_n) begin
    if (!audio_rst_n) begin
      output_gain_q23_a1 <= '0; output_gain_q23_a2 <= '0;
      output_mute_a1 <= 1'b1; output_mute_a2 <= 1'b1;
      output_gain_ramp_step_a1 <= '0; output_gain_ramp_step_a2 <= '0;
      limiter_threshold_q23_a1 <= '0; limiter_threshold_q23_a2 <= '0;
      loopback_enable_a1 <= 1'b0; loopback_enable_a2 <= 1'b0;
      loopback_error_select_a1 <= 1'b0; loopback_error_select_a2 <= 1'b0;
    end else begin
      output_gain_q23_a1 <= output_gain_q23; output_gain_q23_a2 <= output_gain_q23_a1;
      output_mute_a1 <= output_mute; output_mute_a2 <= output_mute_a1;
      output_gain_ramp_step_a1 <= output_gain_ramp_step; output_gain_ramp_step_a2 <= output_gain_ramp_step_a1;
      limiter_threshold_q23_a1 <= limiter_threshold_q23; limiter_threshold_q23_a2 <= limiter_threshold_q23_a1;
      loopback_enable_a1 <= loopback_enable; loopback_enable_a2 <= loopback_enable_a1;
      loopback_error_select_a1 <= loopback_error_select; loopback_error_select_a2 <= loopback_error_select_a1;
    end
  end

  // Live loopback: direct ADC->DAC passthrough, bypassing the FxLMS core
  // entirely, reusing the already-verified audio_output_stage/i2s_tx path
  // (so gain/mute/limiter still apply, and force_mute/fault gating still
  // protects the output). Mirrors zu15mini's original LOOPBACK_CTRL
  // concept (axi_control_regs.sv: enable + error/ref channel select) --
  // adc_ref_q23/adc_err_q23 are already in the audio_clk domain (same as
  // y_out_audio), so no CDC is needed for the mux itself, only for the two
  // slowly-changing control bits above.
  wire signed [23:0] loopback_sample = loopback_error_select_a2 ? adc_err_q23 : adc_ref_q23;
  wire signed [23:0] y_in_selected = loopback_enable_a2 ? loopback_sample : y_out_audio;
  wire y_in_selected_valid = loopback_enable_a2 ? adc_frame_valid : y_out_audio_valid;

  wire signed [23:0] dac_left_q23, dac_right_q23;
  wire saturated;
  audio_output_stage #(.DW(24)) audio_output_stage_i (
    .audio_clk(audio_clk), .audio_rst_n(audio_active_rst_n),
    .y_in(y_in_selected), .y_in_valid(y_in_selected_valid),
    .gain_q23(output_gain_q23_a2), .limiter_threshold_q23(limiter_threshold_q23_a2),
    .mute(output_mute_a2), .force_mute(!audio_mmcm_locked || fault_a2),
    .gain_ramp_step(output_gain_ramp_step_a2),
    .dac_left_q23(dac_left_q23), .dac_right_q23(dac_right_q23), .saturated(saturated)
  );

  wire [23:0] adc_peak_q23_audio, dac_peak_q23_audio;
  peak_meter #(.DW(24)) adc_peak_i (
    .clk(audio_clk), .rst_n(audio_active_rst_n),
    .sample_in(adc_ref_q23), .sample_valid(adc_frame_valid), .peak_q23(adc_peak_q23_audio)
  );
  peak_meter #(.DW(24)) dac_peak_i (
    .clk(audio_clk), .rst_n(audio_active_rst_n),
    .sample_in(dac_left_q23), .sample_valid(y_in_selected_valid), .peak_q23(dac_peak_q23_audio)
  );
  logic [23:0] adc_peak_q23_sync1, adc_peak_q23_sync2;
  logic [23:0] dac_peak_q23_sync1, dac_peak_q23_sync2;
  always_ff @(posedge pl_clk or negedge dma_resetn) begin
    if (!dma_resetn) begin
      adc_peak_q23_sync1 <= '0; adc_peak_q23_sync2 <= '0;
      dac_peak_q23_sync1 <= '0; dac_peak_q23_sync2 <= '0;
    end else begin
      adc_peak_q23_sync1 <= adc_peak_q23_audio; adc_peak_q23_sync2 <= adc_peak_q23_sync1;
      dac_peak_q23_sync1 <= dac_peak_q23_audio; dac_peak_q23_sync2 <= dac_peak_q23_sync1;
    end
  end
  assign adc_peak_q23 = adc_peak_q23_sync2;
  assign dac_peak_q23 = dac_peak_q23_sync2;

  wire dac_tx_frame_tick = audio_active_rst_n_tx && bclk_fall_en_tx && !lrclk_tx && bit_pos_tx == 0;
  wire audio_rx_frame_tick = audio_active_rst_n && bclk_fall_en && !lrclk && bit_pos == 0;
  wire signed [23:0] dac_tx_left_q23, dac_tx_right_q23;
  wire dac_cdc_overflow, dac_cdc_underflow;
  audio_dac_cdc_upsample #(.DW(24)) dac_cdc_upsample_i (
    .wr_clk(audio_clk), .wr_rst_n(audio_active_rst_n),
    .wr_left(dac_left_q23), .wr_right(dac_right_q23), .wr_valid(audio_rx_frame_tick),
    .rd_clk(audio_clk_tx), .rd_rst_n(audio_active_rst_n_tx), .frame_tick(dac_tx_frame_tick),
    .rd_left(dac_tx_left_q23), .rd_right(dac_tx_right_q23),
    .fifo_overflow(dac_cdc_overflow), .fifo_underflow(dac_cdc_underflow)
  );

  wire i2s_tx_sdata;
  i2s_tx #(.DW(24)) i2s_tx_i (
    .audio_clk(audio_clk_tx), .audio_rst_n(audio_active_rst_n_tx),
    .lrclk(lrclk_tx), .bclk_fall_en(bclk_fall_en_tx), .bit_pos(bit_pos_tx),
    .dac_left_q23(dac_tx_left_q23), .dac_right_q23(dac_tx_right_q23),
    .sdata(i2s_tx_sdata)
  );

  assign i2s_dac_mclk  = mclk_tx;
  assign i2s_dac_lrclk = lrclk_tx;
  assign i2s_dac_bclk  = bclk_tx;
  assign i2s_dac_sdata = i2s_tx_sdata;
  assign i2s_adc_mclk  = mclk;
  assign i2s_adc_lrclk = lrclk;
  assign i2s_adc_bclk  = bclk;

endmodule
