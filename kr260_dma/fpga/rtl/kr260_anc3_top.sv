`timescale 1ns/1ps
// ANC3: exactly three ANC cores (FxLMS, anc-engine, reference-only).
// KR260 combined FxLMS + DMA audio top level ("Stage C" of
// docs/kr260_axil_live_anc_port.md): adds kr260_audio's axi_dma-based WAV
// record/playback path onto kr260_axil_top.sv's live-ANC datapath, sharing
// the ONE physical Pmod I2S2 front end between both. Unlike the first
// draft of this file, WAV control lives entirely in kr260_axil_regs.sv
// (widened MODE + new CW_WAV_CTRL/SW_AUDIO_STATUS fields) -- there is no
// second axi_gpio IP here. One control interface for the whole combined
// design, and selecting MODE=WAV (3'd4) structurally forces the shared
// FxLMS core idle (see arbiter_mode below), not just documented operator
// discipline.
//
// The ANC/loopback/Phase4 datapath (I2S RX -> arbiter -> live/phase4 core
// -> output stage -> I2S TX) is otherwise unchanged from kr260_axil_top.sv
// -- same RTL, reused verbatim, same wiring.
module kr260_anc3_top #(
  parameter integer ENGINE_UPDATE_OBJECTIVE = 0
) (
  // External 25MHz oscillator, pin C3 -- same audio MMCM reference already
  // established and proven in kr260_top.sv / kr260_axil_top.sv.
  input  wire clk_25m,

  output wire fan_en_b,

  // Pmod I2S2 on PMOD1, identical wiring to kr260_top.sv / kr260_axil_top.sv.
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
  wire core_idle, audio_rx_frame_tick;

  // axi_dma's AXI-stream ports, added to the AXI-Lite BD by
  // extend_bd_axil_dma.tcl (M_AXI_HPM1_FPD for its own control regs,
  // S_AXI_HP0_FPD for DDR access -- both confirmed unused elsewhere in
  // this BD, no conflict with the existing M_AXI_HPM0_LPD register path).
  wire [63:0] dma_mm2s_tdata, dma_s2mm_tdata;
  wire [7:0] dma_mm2s_tkeep, dma_s2mm_tkeep;
  // S_AXIS_S2MM_tkeep is an INPUT to axi_dma with no other driver
  // (i2s_record_stream has no m_tkeep port at all) -- tie off "all bytes
  // valid", matching kr260_top.sv's own established pattern exactly (real
  // bug found on real hardware: recording failed outright with this left
  // floating/undriven). M_AXIS_MM2S_tkeep, by contrast, is an OUTPUT of
  // axi_dma_0 (a genuine, dynamically-computed byte-strobe register
  // inside the IP, confirmed via its post-synthesis netlist -- not a
  // tied constant) that nothing downstream even reads
  // (i2s_playback_stream has no s_tkeep input either): the top-level
  // `assign` this project's own kr260_top.sv/kr260_axil_dma_top.sv used
  // to also apply to dma_mm2s_tkeep was a dead, conflicting second driver
  // on that net for no functional purpose. Left as a passive wire here.
  assign dma_s2mm_tkeep = 8'hFF;
  wire dma_mm2s_tlast, dma_mm2s_tvalid, dma_mm2s_tready;
  wire dma_s2mm_tlast, dma_s2mm_tvalid, dma_s2mm_tready;
  // playback_fifo_overflow (i2s_playback_stream's audio_cdc_fifo WRITE
  // side, wr_clk=pl_clk) and record_fifo_underflow (i2s_record_stream
  // hardwires this to constant 0) are already pl_clk-native/constant --
  // no CDC needed, fed straight to kr260_axil_regs below.
  wire playback_fifo_overflow, record_fifo_underflow;
  // record_fifo_overflow (i2s_record_stream's audio_cdc_fifo WRITE side,
  // wr_clk=audio_clk) and playback_fifo_underflow (i2s_playback_stream's
  // READ side, rd_clk=audio_clk) are genuinely audio_clk-domain signals
  // sampled by kr260_axil_regs's ACLK(=pl_clk)-domain always_ff -- an
  // unsynchronized CDC crossing found via
  // docs/kr260_axil_dma_claude_followup_review.md's review, confirmed
  // real (unlike that review's other two signals cited alongside these,
  // dac_cdc_overflow/dac_cdc_underflow below, which are simply
  // unconnected to anything). Synchronized with the same 2-flop pattern
  // fxlms_live_stream.sv already uses for adc_fifo_overflow -- see the
  // record_fifo_overflow_a2/playback_fifo_underflow_a2 sync chain near
  // this module's other pl_clk synchronizers.
  wire record_fifo_overflow_raw, playback_fifo_underflow_raw;
  wire record_fifo_overflow, playback_fifo_underflow;
  wire dac_cdc_overflow, dac_cdc_underflow; // pre-existing gap, unrelated to Stage C -- see kr260_axil_top.sv, left as-is
  wire signed [23:0] playback_left_q23, playback_right_q23;
  wire playback_sample_valid;

  //-------------------------------------------------------------------------
  // Control/coefficient interface: kr260_axil_regs.sv lives inside the BD
  // (kria_axil_kit), reached from the PS via M_AXI_HPM0_LPD + an
  // axi_interconnect (see extend_bd_axil.tcl / integrate_axil_regs.tcl).
  // Its control/status ports are exposed flat at the BD boundary
  // (expose_axil_regs_ports.tcl / add_phase4_ports.tcl / this design's
  // own upgrade_ip step for the new WAV ports) -- wired here exactly like
  // kr260_axil_top.sv wires the same instance.
  //-------------------------------------------------------------------------
  wire dma_sw_reset, audio_enable, id_enable;
  wire audio_ch_swap, audio_ref_invert, audio_err_invert;
  wire signed [23:0] output_gain_q23;
  wire [31:0] ref_input_gain_q16, err_input_gain_q16;
  wire output_mute;
  wire [7:0] output_gain_ramp_step;
  wire [23:0] limiter_threshold_q23;
  wire [31:0] watchdog_cycles;
  wire heartbeat, record_source_raw;
  wire loopback_enable, loopback_error_select;
  wire wav_replay_enable, wav_record_enable, wav_fabric_reset;
  wire [31:0] wav_record_frames;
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
  // Reset default is Phase 5 live (3'd2), so all existing behavior is
  // unchanged unless software opts in. MODE=4 is WAV; MODE=5 is the
  // MODE=5 is reserved and muted; MODE=6 is anc-engine; MODE=7 is reference-only.
  wire [2:0] mode;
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
    .ref_input_gain_q16(ref_input_gain_q16), .err_input_gain_q16(err_input_gain_q16),
    .output_gain_ramp_step(output_gain_ramp_step), .limiter_threshold_q23(limiter_threshold_q23),
    .watchdog_cycles(watchdog_cycles), .heartbeat(heartbeat), .record_source_raw(record_source_raw),
    .loopback_enable(loopback_enable), .loopback_error_select(loopback_error_select),
    .wav_replay_enable(wav_replay_enable), .wav_record_enable(wav_record_enable),
    .wav_fabric_reset(wav_fabric_reset), .wav_record_frames(wav_record_frames),
    .load_shat(load_shat), .shat_load_addr(shat_load_addr), .shat_load_data(shat_load_data),
    .shat_read_addr(shat_read_addr), .shat_read_data(shat_read_data),
    .busy(busy), .audio_clk_locked(audio_clk_locked_pl),
    .adc_fifo_overflow(adc_fifo_overflow), .adc_fifo_underflow(adc_fifo_underflow),
    .dac_fifo_overflow(dac_fifo_overflow), .dac_fifo_underflow(dac_fifo_underflow),
    .playback_fifo_overflow(playback_fifo_overflow), .playback_fifo_underflow(playback_fifo_underflow),
    .record_fifo_overflow(record_fifo_overflow), .record_fifo_underflow(record_fifo_underflow),
    .live_faults(live_faults), .adc_peak_q23(adc_peak_q23), .dac_peak_q23(dac_peak_q23),
    .id_completed(id_completed), .capture_drop_count(capture_drop_count),
    .mode(mode),
    .dplant_coef_load(dplant_coef_load), .dplant_coef_load_addr(dplant_coef_load_addr),
    .dplant_coef_load_data(dplant_coef_load_data),
    .p4_x_in(p4_x_in), .p4_d_in(p4_d_in), .p4_sample_commit(p4_sample_commit),
    .p4_y_out(p4_y_out), .p4_e_out(p4_e_out), .p4_result_count(p4_result_count),
    .core_idle(core_idle),
    .M_AXIS_MM2S_tdata(dma_mm2s_tdata), .M_AXIS_MM2S_tkeep(dma_mm2s_tkeep),
    .M_AXIS_MM2S_tlast(dma_mm2s_tlast), .M_AXIS_MM2S_tvalid(dma_mm2s_tvalid),
    .M_AXIS_MM2S_tready(dma_mm2s_tready),
    .S_AXIS_S2MM_tdata(dma_s2mm_tdata), .S_AXIS_S2MM_tkeep(dma_s2mm_tkeep),
    .S_AXIS_S2MM_tlast(dma_s2mm_tlast), .S_AXIS_S2MM_tvalid(dma_s2mm_tvalid),
    .S_AXIS_S2MM_tready(dma_s2mm_tready)
  );

  // Shared FxLMS core mode arbitration. fxlms_core_arbiter itself still
  // only knows about 2'd0-3 (Phase3/4/5/idle) -- translate explicitly
  // rather than truncate WDATA[1:0] (truncating 3'd4/5/6/7 down to 2 bits
  // would alias onto real Phase3/4/5/idle encodings, a real footgun).
  // MODE=WAV (4), reserved mode 5, MODE=anc-engine (6), and 7 land on idle here,
  // structurally guaranteeing the shared core goes idle the instant
  // software selects WAV mode -- not just documented discipline.
  logic [1:0] arbiter_mode;
  always_comb begin
    case (mode)
      3'd0:    arbiter_mode = 2'd0; // Phase3 (unused)
      3'd1:    arbiter_mode = 2'd1; // Phase4
      3'd2:    arbiter_mode = 2'd2; // Phase5 FxLMS live (default)
      default: arbiter_mode = 2'd3; // 3=idle, 4=WAV, 5=reserved, 6=anc-engine, 7=reference-only
    endcase
  end
  wire wav_mode_pl = (mode == 3'd4);

  // dma_sw_reset resets this design's shared-core fabric (arbiter, live
  // stream, Phase4 bridge, output-stage sync flops -- everything except
  // the AXI-Lite control path itself and the WAV datapath below), same
  // convention kr260_axil_top.sv already uses for its DMA_RESET bit.
  wire dma_resetn;
  dma_reset_ctrl dma_reset_ctrl_i (
    .clk(pl_clk), .base_resetn(pl_resetn),
    .reset_btn_n(1'b1), .sw_reset(dma_sw_reset),
    .dma_resetn(dma_resetn)
  );

  // WAV datapath's own, independently-triggerable reset (Stage C
  // addition) -- axi_dma's Reset bit resets the WHOLE IP core regardless
  // of which channel issues it (PG021), and more generally resetting a
  // live WAV transfer shouldn't need to also blow away an in-flight
  // ANC/Phase4 session on the shared core. wav_fabric_reset alone
  // achieves that direction. The reverse direction matters too, though:
  // i2s_record_stream/i2s_playback_stream's OWN internal audio_cdc_fifo
  // has its audio-clock-domain side reset by audio_active_rst_n, itself
  // derived from dma_resetn (see below) -- if this pl_clk-side reset were
  // based on a fully independent pl_resetn-only lineage instead, pulsing
  // wav_fabric_reset alone would reset only the pl_clk side of that CDC
  // FIFO while leaving its audio-domain side's pointer state untouched,
  // desyncing the two and hanging the datapath (confirmed on real
  // hardware: every S2MM record transfer stuck, never reaching Idle).
  // Basing this reset on dma_resetn (not raw pl_resetn) keeps both sides
  // coordinated on every DMA_RESET, while wav_fabric_reset still provides
  // the one-directional additional isolation the WAV path needs.
  wire wav_resetn;
  dma_reset_ctrl wav_reset_ctrl_i (
    .clk(pl_clk), .base_resetn(dma_resetn),
    .reset_btn_n(1'b1), .sw_reset(wav_fabric_reset),
    .dma_resetn(wav_resetn)
  );

  //-------------------------------------------------------------------------
  // Audio clock domain -- identical MMCM/reset-sync structure to
  // kr260_top.sv/kr260_axil_top.sv (already proven on this board):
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

  // Raw DMA record path (Stage C addition). Tap point is deliberately the
  // RAW, pre ch-swap/invert ADC samples -- ch_swap/ref_invert/err_invert
  // are an ANC-semantic correction (which physical mic is "reference" vs
  // "error", sign convention for the adaptive filter) with no meaning for
  // someone recording a literal WAV of the two physical channels; applying
  // an unwanted sign flip to a WAV recording for no listener-facing reason
  // would be actively surprising. Stream format matches kr260_audio's
  // existing convention exactly: one 64-bit beat per stereo frame, left in
  // bits [23:0], right in bits [55:32]. Own independent reset domain
  // (wav_resetn, not dma_resetn) -- see the dma_reset_ctrl instances above.
  // Marker is sampled with each ADC frame; bit 24 of its DMA word records
  // whether live ANC was enabled. The record bridge is independent of the
  // arbiter mode, so it can drain ADC samples while the core runs live.
  logic anc_marker_a1, anc_marker_a2;
  always_ff @(posedge audio_clk or negedge audio_active_rst_n) begin
    if (!audio_active_rst_n) begin
      anc_marker_a1 <= 1'b0;
      anc_marker_a2 <= 1'b0;
    end else begin
      anc_marker_a1 <= ((mode == 3'd2) || (mode == 3'd6) || (mode == 3'd7)) && !id_enable && !output_mute;
      anc_marker_a2 <= anc_marker_a1;
    end
  end
  // FXE3 bounded debug layout: same REC2 packet format and bandwidth, but
  // channel 0/1 are held pre-output-stage y and physical DAC at ADC frame edge.
  // This replaces raw mic channels, never silently interleaves them.
  logic [2:0] trace_pl, trace_a1, trace_a2;
  logic signed [23:0] trace_dac_command;
  logic signed [23:0] trace_y;
  wire signed [23:0] trace_dac;
  always_ff @(posedge pl_clk) begin
    if(!dma_resetn) trace_pl<=0;
    else if(load_shat && shat_load_addr==1002) trace_pl<=shat_load_data[2:0];
  end
  always_ff @(posedge audio_clk or negedge audio_rst_n) begin
    if(!audio_rst_n) begin trace_a1<=0;trace_a2<=0;end
    else begin trace_a1<=trace_pl;trace_a2<=trace_a1;end
  end
  wire [63:0] legacy_record_data, trace_record_data;
  wire legacy_record_valid,legacy_record_ready,legacy_record_last,legacy_record_overflow;
  wire trace_record_valid,trace_record_ready,trace_record_last,trace_record_overflow;
  wire trace_select=trace_pl==4;
  assign dma_s2mm_tdata=trace_select?trace_record_data:legacy_record_data;
  assign dma_s2mm_tvalid=trace_select?trace_record_valid:legacy_record_valid;
  assign dma_s2mm_tlast=trace_select?trace_record_last:legacy_record_last;
  assign trace_record_ready=trace_select&&dma_s2mm_tready;
  assign legacy_record_ready=!trace_select&&dma_s2mm_tready;
  wire [127:0] replay_latest;
  wire replay_overflow;
  assign record_fifo_overflow_raw=legacy_record_overflow|trace_record_overflow|replay_overflow;
  logic [31:0] trace_frame_id;
  always_ff @(posedge audio_clk or negedge audio_active_rst_n) begin
    if(!audio_active_rst_n) trace_frame_id<=0;
    else if(adc_frame_valid) trace_frame_id<=trace_frame_id+1;
  end
  // First three words are simultaneous audio-boundary values. The latest
  // completed core transaction has its OWN sequence and may repeat per frame.
  wire [255:0] trace_frame={replay_latest,trace_frame_id,
    8'hd3,trace_dac_command,8'h00,adc_right_q23,
    5'b0,replay_overflow,(replay_latest[31:24]==8'h01),anc_marker_a2,adc_left_q23};
  anc_trace_record_stream trace_record_i(
    .audio_clk(audio_clk),.audio_rst_n(audio_active_rst_n),
    .sample_data(trace_frame),.sample_valid(adc_frame_valid),
    .clk(pl_clk),.rst_n(wav_resetn),.enable(wav_record_enable&&trace_select),
    .frame_limit(wav_record_frames),.m_tdata(trace_record_data),
    .m_tvalid(trace_record_valid),.m_tlast(trace_record_last),.m_tready(trace_record_ready),
    .fifo_overflow(trace_record_overflow));
  i2s_record_stream #(.DW(24), .PACKET_FRAMES(256),
    .FIFO_DEPTH_LOG2(12), .FINITE_CAPTURE(1)) record_stream_i (
    .audio_clk(audio_clk), .audio_rst_n(audio_active_rst_n),
    .sample_left(trace_a2[1] ? trace_dac_command : (trace_a2[0] ? trace_y : adc_left_q23)),
    .sample_right(trace_a2==2 ? adc_right_q23 : (trace_a2==3 ? adc_left_q23 : (trace_a2[0] ? trace_dac : adc_right_q23))),
    .sample_valid(adc_frame_valid), .anc_active(anc_marker_a2),
    .clk(pl_clk), .rst_n(wav_resetn),
    .enable(wav_record_enable && trace_pl!=4), .frame_limit(wav_record_frames), .m_tdata(legacy_record_data),
    .m_tvalid(legacy_record_valid), .m_tready(legacy_record_ready),
    .m_tlast(legacy_record_last), .fifo_overflow(legacy_record_overflow),
    .fifo_underflow(record_fifo_underflow)
  );

  // Raw DMA playback path (Stage C addition). Selected at the DAC source
  // only while MODE==WAV (see dac_source_left/right_q23 below); own
  // independent reset domain (wav_resetn), same reasoning as the record
  // path above.
  i2s_playback_stream #(.DW(24)) playback_stream_i (
    .clk(pl_clk), .rst_n(wav_resetn), .enable(wav_replay_enable),
    .s_tdata(dma_mm2s_tdata), .s_tvalid(dma_mm2s_tvalid),
    .s_tready(dma_mm2s_tready), .audio_clk(audio_clk),
    .audio_rst_n(audio_active_rst_n), .frame_tick(audio_rx_frame_tick),
    .sample_left(playback_left_q23), .sample_right(playback_right_q23),
    .sample_valid(playback_sample_valid),
    .fifo_overflow(playback_fifo_overflow), .fifo_underflow(playback_fifo_underflow_raw)
  );

  // 2-flop synchronizer for the two genuinely audio_clk-domain WAV fifo
  // fault signals into pl_clk before kr260_axil_regs latches them -- see
  // the wire-declaration comment above for why only these two (of the
  // four WAV fifo status signals) need this.
  logic record_fifo_overflow_a1, record_fifo_overflow_a2;
  logic playback_fifo_underflow_a1, playback_fifo_underflow_a2;
  always_ff @(posedge pl_clk or negedge dma_resetn) begin
    if (!dma_resetn) begin
      record_fifo_overflow_a1 <= 1'b0; record_fifo_overflow_a2 <= 1'b0;
      playback_fifo_underflow_a1 <= 1'b0; playback_fifo_underflow_a2 <= 1'b0;
    end else begin
      record_fifo_overflow_a1 <= record_fifo_overflow_raw; record_fifo_overflow_a2 <= record_fifo_overflow_a1;
      playback_fifo_underflow_a1 <= playback_fifo_underflow_raw; playback_fifo_underflow_a2 <= playback_fifo_underflow_a1;
    end
  end
  assign record_fifo_overflow = record_fifo_overflow_a2;
  assign playback_fifo_underflow = playback_fifo_underflow_a2;

  wire signed [23:0] adc_ref_raw = audio_ch_swap ? adc_right_q23 : adc_left_q23;
  wire signed [23:0] adc_err_raw = audio_ch_swap ? adc_left_q23  : adc_right_q23;
  wire signed [23:0] adc_ref_polarity = audio_ref_invert ? -adc_ref_raw : adc_ref_raw;
  wire signed [23:0] adc_err_polarity = audio_err_invert ? -adc_err_raw : adc_err_raw;
  // Software writes both gain words while audio is disabled; hold them
  // steady throughout each run and synchronize into the ADC clock domain.
  logic [31:0] ref_gain_a1, ref_gain_a2, err_gain_a1, err_gain_a2;
  always_ff @(posedge audio_clk or negedge audio_rst_n) begin
    if (!audio_rst_n) begin
      ref_gain_a1 <= 32'h0001_0000; ref_gain_a2 <= 32'h0001_0000;
      err_gain_a1 <= 32'h0001_0000; err_gain_a2 <= 32'h0001_0000;
    end else begin
      ref_gain_a1 <= ref_input_gain_q16; ref_gain_a2 <= ref_gain_a1;
      err_gain_a1 <= err_input_gain_q16; err_gain_a2 <= err_gain_a1;
    end
  end
  function automatic signed [23:0] scale_input(input signed [23:0] sample, input [31:0] gain_q16);
    logic signed [56:0] product, scaled;
    begin
      product = sample * $signed({1'b0, gain_q16});
      scaled = product >>> 16;
      if (scaled > 57'sd8388607) scale_input = 24'sh7fffff;
      else if (scaled < -57'sd8388608) scale_input = 24'sh800000;
      else scale_input = scaled[23:0];
    end
  endfunction
  wire signed [23:0] adc_ref_q23 = scale_input(adc_ref_polarity, ref_gain_a2);
  wire signed [23:0] adc_err_q23 = scale_input(adc_err_polarity, err_gain_a2);

  //-------------------------------------------------------------------------
  // Shared FxLMS core via the byte-for-byte-unmodified zu15mini
  // fxlms_core_arbiter.sv -- see kr260_axil_top.sv's header comment for
  // why it's kept at its original full port list rather than trimmed.
  //-------------------------------------------------------------------------
  wire core_sample_tick, core_start_anc;
  wire signed [23:0] core_x_in, core_err_in;
  wire core_err_valid;
  wire core_start_id;
  wire signed [23:0] core_probe_in, core_mic_in;
  wire core_id_done;
  wire fxlms_idle, fxlms_y_valid;
  wire signed [23:0] fxlms_y_out;
  wire engine_mode = (mode == 3'd6);
  wire reference_mode = (mode == 3'd7);
  wire reference_idle,reference_loaded,reference_y_valid;
  wire signed [23:0] reference_y_out,reference_path_data;
  wire [4:0] reference_faults;
  wire engine_idle, engine_y_valid;
  wire signed [23:0] engine_y_out, fxlms_shat_read_data;
  wire [23:0] engine_debug_data, engine_path_data;
  logic [1:0] coefficient_read_bank;
  // Reserved upload 1004: FxLMS NLMS normalized step (Q1.23, 1..8388607;
  // 0 = original fixed-mu FxLMS). Accepted only while the shared core is idle;
  // the core latches it at start_anc and applies it to live (MODE 2) only.
  logic [23:0] fxlms_nlms_mu_q23;
  wire  [23:0] fxlms_nlms_gain;
  wire  [63:0] fxlms_xf_pwr;
  always_ff @(posedge pl_clk) begin
    if(!dma_resetn) fxlms_nlms_mu_q23<='0;
    else if(load_shat && shat_load_addr==1004 && core_idle)
      fxlms_nlms_mu_q23<=shat_load_data[23] ? 24'd0 : shat_load_data;
  end
  // NLMS readback: 850 mu, 851 capability magic 'NLM', 852 last gain (Q19),
  // 853/854 running xf power low/high 24 bits. Coherent after a run stops.
  wire [23:0] fxlms_nlms_read = shat_read_addr==850 ? fxlms_nlms_mu_q23 :
                                shat_read_addr==851 ? 24'h4E4C4D :
                                shat_read_addr==852 ? fxlms_nlms_gain :
                                shat_read_addr==853 ? fxlms_xf_pwr[23:0] : fxlms_xf_pwr[47:24];
  // Reserved upload 1001 selects readback only. It never changes coefficients.
  always_ff @(posedge pl_clk) begin
    if(!dma_resetn) coefficient_read_bank<=0;
    else if(load_shat && shat_load_addr==1001 && core_idle)
      coefficient_read_bank<=shat_load_data[1:0];
  end
  wire engine_response = !engine_idle || engine_y_valid ||
    (engine_mode && reference_idle && !reference_y_valid && fxlms_idle && !fxlms_y_valid);
  wire reference_response = !reference_idle || reference_y_valid ||
    (reference_mode && engine_idle && !engine_y_valid && fxlms_idle && !fxlms_y_valid);
  assign core_idle = reference_response ? reference_idle : engine_response ? engine_idle : fxlms_idle;
  logic [319:0] engine_guard_sync1, engine_guard_sync2;
  wire [319:0] engine_guard_telemetry;
  wire [31:0] engine_guard_word = engine_guard_sync2 >> (((shat_read_addr-800)>>1)*32);
  wire [23:0] engine_guard_data = shat_read_addr[0] ? {16'b0,engine_guard_word[31:24]} : engine_guard_word[23:0];
  assign shat_read_data = (shat_read_addr>=850 && shat_read_addr<=854) ? fxlms_nlms_read :
                         (shat_read_addr>=840 && shat_read_addr<=843) ? reference_path_data : (shat_read_addr>=800 && shat_read_addr<820) ? engine_guard_data :
                         (shat_read_addr >= 750) ? engine_debug_data :
                         coefficient_read_bank==1 ? 24'd0 :
                         coefficient_read_bank==2 ? engine_path_data : coefficient_read_bank==3 ? reference_path_data : fxlms_shat_read_data;
  // Split diagnostic words are only coherent when software stops the run.
  always_ff @(posedge pl_clk) begin
    engine_guard_sync1<=engine_guard_telemetry;
    engine_guard_sync2<=engine_guard_sync1;
  end
  wire signed [23:0] core_y_out;
  wire core_y_valid;

  // Phase 4 (digital closed-loop) bundle -- driven by fxlms_closed_loop_stream
  // below when MODE selects it; harmless (arbiter simply won't route them to
  // the core) when MODE selects anything else.
  wire p4_sample_tick_w, p4_start_anc_w;
  wire signed [23:0] p4_x_in_w, p4_err_in_w;
  wire p4_err_valid_w;

  fxlms_core_arbiter #(.DW(24), .PATH_LEN(750), .CTRL_LEN(1050), .NLMS_ENABLE(1'b1)) core_arb_i (
    .clk(pl_clk), .rst_n(dma_resetn), .mode(arbiter_mode),
    .load_shat(load_shat && shat_load_addr<750), .shat_load_addr(shat_load_addr), .shat_load_data(shat_load_data),
    .p3_sample_tick(1'b0), .p4_sample_tick(p4_sample_tick_w), .p5_sample_tick(core_sample_tick),
    .p3_start_anc(1'b0), .p4_start_anc(p4_start_anc_w), .p5_start_anc(core_start_anc),
    .p3_x_in('0), .p4_x_in(p4_x_in_w), .p5_x_in(core_x_in),
    .p3_err_in('0), .p4_err_in(p4_err_in_w), .p5_err_in(core_err_in),
    .p3_err_valid(1'b1), .p4_err_valid(p4_err_valid_w), .p5_err_valid(core_err_valid),
    .p5_start_id(core_start_id), .p5_probe_in(core_probe_in), .p5_mic_in(core_mic_in),
    .shat_read_addr(shat_read_addr), .shat_read_data(fxlms_shat_read_data), .id_done(core_id_done),
    .idle(fxlms_idle), .y_out(fxlms_y_out), .y_valid(fxlms_y_valid),
    .p5_nlms_mu_q23(fxlms_nlms_mu_q23), .nlms_gain(fxlms_nlms_gain), .xf_pwr(fxlms_xf_pwr)
  );

  anc_engine_core #(.UPDATE_OBJECTIVE(ENGINE_UPDATE_OBJECTIVE)) engine_i (
    .clk(pl_clk), .rst_n(dma_resetn),
    .start_anc(core_start_anc && engine_mode), .sample_tick(core_sample_tick && engine_mode),
    .load_shat(load_shat), .shat_addr(shat_load_addr), .shat_data(shat_load_data),
    .x_in(core_x_in), .err_in(core_err_in),
    .debug_addr(shat_read_addr), .debug_data(engine_debug_data), .path_read_data(engine_path_data),
    .idle(engine_idle), .y_out(engine_y_out), .y_valid(engine_y_valid)
  );
  reference_only_board_core reference_i(
    .clk(pl_clk),.rst_n(dma_resetn),.audio_enable,.selected(reference_mode),.mode,
    .load_word(load_shat),.address(shat_load_addr),.read_address(shat_read_addr),.data(shat_load_data),
    .reference_in(core_x_in),.sample_tick(core_sample_tick),.transport_fault(|live_faults),
    .idle(reference_idle),.loaded(reference_loaded),.result_valid(reference_y_valid),
    .result(reference_y_out),.read_data(reference_path_data),.faults(reference_faults));
  anc_replay_telemetry replay_observer_i(
    .clk(pl_clk),.rst_n(dma_resetn),.audio_clk(audio_clk),.audio_rst_n(audio_active_rst_n),
    .sample_tick(core_sample_tick && (mode==3'd2 || reference_mode) && !id_enable && trace_pl==4),
    .result_valid(reference_response?reference_y_valid:fxlms_y_valid),.x(core_x_in),.e(core_err_in),.y(reference_response?reference_y_out:fxlms_y_out),
    .latest(replay_latest),.overflow_audio(replay_overflow));
  assign core_y_out = reference_response ? reference_y_out : engine_response ? engine_y_out : fxlms_y_out;
  assign core_y_valid = reference_response ? reference_y_valid : engine_response ? engine_y_valid : fxlms_y_valid;

  //-------------------------------------------------------------------------
  // Phase 4: digital closed loop. fxlms_closed_loop_stream.sv and
  // secondary_path_fir.sv reused unmodified from zu15mini; the AXI-stream
  // front end that zu15mini feeds from axi_dma is instead driven by
  // axil_phase4_bridge.sv, a register-triggered single-beat adapter (this
  // project's register-driven Phase-4 delivery; the DMA channels above are
  // reserved for the independent WAV playback/record path, never Phase 4).
  // enable is arbiter_mode-gated so it's inert whenever anything else is
  // selected.
  //-------------------------------------------------------------------------
  wire [63:0] p4_s_tdata, p4_m_tdata;
  wire p4_s_tvalid, p4_s_tready, p4_m_tvalid, p4_m_tready;

  fxlms_closed_loop_stream #(.DW(24), .PATH_LEN(750), .CTRL_LEN(1050), .S_LEN(750)) phase4_i (
    .clk(pl_clk), .rst_n(dma_resetn), .enable(arbiter_mode == 2'd1),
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
  // Live I2S closed loop. The independent WAV DMA recording path above is
  // intentionally separate from this module's own diagnostic AXIS tap,
  // which is still simply never read (m_tready tied high so it can never
  // apply backpressure to the live audio path, per fxlms_live_stream.sv's
  // own single-entry-register/drop-and-count design for exactly this
  // case) -- piping that tap onto the DMA record path is a later stretch
  // goal (simultaneous live-ANC + background recording), not this pass.
  //-------------------------------------------------------------------------
  wire signed [23:0] y_out_audio;
  wire y_out_audio_valid;
  wire [63:0] rec_tdata; wire [7:0] rec_tkeep; wire rec_tlast, rec_tvalid;

  fxlms_live_stream #(.DW(24), .PATH_LEN(750), .CTRL_LEN(1050)) live_i (
    // arbiter_mode-gated (matching zu15mini's own replay_enable &&
    // (mode==2'd2) pattern): required now that MODE is genuinely
    // switchable, so this wrapper doesn't misinterpret the shared core's
    // Phase-4 activity (or idle-while-WAV) as its own live-ANC result.
    .clk(pl_clk), .rst_n(dma_resetn), .enable(audio_enable && ((arbiter_mode == 2'd2) || engine_mode || reference_mode)),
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
  logic wav_mode_a1, wav_mode_a2;
  always_ff @(posedge audio_clk or negedge audio_rst_n) begin
    if (!audio_rst_n) begin
      output_gain_q23_a1 <= '0; output_gain_q23_a2 <= '0;
      output_mute_a1 <= 1'b1; output_mute_a2 <= 1'b1;
      output_gain_ramp_step_a1 <= '0; output_gain_ramp_step_a2 <= '0;
      limiter_threshold_q23_a1 <= '0; limiter_threshold_q23_a2 <= '0;
      loopback_enable_a1 <= 1'b0; loopback_enable_a2 <= 1'b0;
      loopback_error_select_a1 <= 1'b0; loopback_error_select_a2 <= 1'b0;
      wav_mode_a1 <= 1'b0; wav_mode_a2 <= 1'b0;
    end else begin
      output_gain_q23_a1 <= output_gain_q23; output_gain_q23_a2 <= output_gain_q23_a1;
      output_mute_a1 <= output_mute; output_mute_a2 <= output_mute_a1;
      output_gain_ramp_step_a1 <= output_gain_ramp_step; output_gain_ramp_step_a2 <= output_gain_ramp_step_a1;
      limiter_threshold_q23_a1 <= limiter_threshold_q23; limiter_threshold_q23_a2 <= limiter_threshold_q23_a1;
      loopback_enable_a1 <= loopback_enable; loopback_enable_a2 <= loopback_enable_a1;
      loopback_error_select_a1 <= loopback_error_select; loopback_error_select_a2 <= loopback_error_select_a1;
      wav_mode_a1 <= wav_mode_pl; wav_mode_a2 <= wav_mode_a1;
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

  always_ff @(posedge audio_clk or negedge audio_active_rst_n) begin
    if(!audio_active_rst_n) trace_y<=0;
    else if(y_in_selected_valid) trace_y<=y_in_selected;
  end
  wire signed [23:0] dac_left_q23, dac_right_q23;
  wire signed [23:0] legacy_dac_left,legacy_dac_right;
  logic unsupported_a1, unsupported_a2;
  logic reference_a1,reference_a2,reference_loaded_a1,reference_loaded_a2;
  logic reference_fault_a1,reference_fault_a2;
  logic signed [23:0] reference_dac_hold;
  always_ff @(posedge audio_clk or negedge audio_active_rst_n) begin
    if(!audio_active_rst_n)begin
      reference_a1<=0;reference_a2<=0;reference_loaded_a1<=0;reference_loaded_a2<=0;
      reference_fault_a1<=1;reference_fault_a2<=1;
    end else begin
      reference_a1<=reference_mode;reference_a2<=reference_a1;
      reference_loaded_a1<=reference_loaded;reference_loaded_a2<=reference_loaded_a1;
      reference_fault_a1<=|reference_faults;reference_fault_a2<=reference_fault_a1;
    end
  end
  wire reference_force_mute = !audio_mmcm_locked || fault_a2 || output_mute_a2 ||
    !reference_loaded_a2 || reference_fault_a2 || output_gain_q23_a2!=24'sd8388607;
  always_ff @(posedge audio_clk or negedge audio_active_rst_n) begin
    if(!audio_active_rst_n)reference_dac_hold<=0;
    else if(!reference_a2 || reference_force_mute)reference_dac_hold<=0;
    else if(y_out_audio_valid)reference_dac_hold<=y_out_audio;
  end
  // Exact DAC-domain core output: avoid a second Q23 multiply/rounding step.
  // Gain word is an explicit enable (8388607) or silent baseline (0) in REF1.
  assign dac_left_q23=unsupported_a2 ? 24'sd0 : reference_a2 ? (reference_force_mute?24'sd0:reference_dac_hold) : legacy_dac_left;
  assign dac_right_q23=unsupported_a2 ? 24'sd0 : reference_a2 ? (reference_force_mute?24'sd0:reference_dac_hold) : legacy_dac_right;
  assign trace_dac=dac_left_q23;
  wire saturated;
  // Reserved mode 5 is inert, including the final DAC path. Drain pending work
  // without admitting new live samples, then discard any held output.
  always_ff @(posedge audio_clk or negedge audio_active_rst_n) begin
    if(!audio_active_rst_n)begin unsupported_a1<=0;unsupported_a2<=0;end
    else begin unsupported_a1<=(mode==3'd5);unsupported_a2<=unsupported_a1;end
  end
  logic engine_a1, engine_a2, guard_reset1, guard_reset2;
  wire engine_trip;
  always_ff @(posedge audio_clk or negedge dma_resetn) begin
    if(!dma_resetn) begin engine_a1<=0;engine_a2<=0;guard_reset1<=0;guard_reset2<=0;end
    else begin engine_a1<=(engine_mode);engine_a2<=engine_a1;guard_reset1<=1;guard_reset2<=guard_reset1;end
  end
  // One session starts at DMA reset. Muted idle frames collect baseline;
  // Engine trips remain latched until the next DMA reset.
  anc_engine_guard engine_guard_i (
    .clk(audio_clk),.rst_n(guard_reset2),.enabled(audio_enable_sync2),
    .active(engine_a2),.frame(adc_frame_valid),.limiter_active(saturated),
    .ref_raw(adc_ref_raw),.err_raw(adc_err_raw),.dac(dac_left_q23),
    .tripped(engine_trip),.telemetry(engine_guard_telemetry)
  );
  audio_output_stage #(.DW(24)) audio_output_stage_i (
    .audio_clk(audio_clk), .audio_rst_n(audio_active_rst_n),
    .y_in(y_in_selected), .y_in_valid(y_in_selected_valid),
    .gain_q23(output_gain_q23_a2), .limiter_threshold_q23(limiter_threshold_q23_a2),
    .mute(output_mute_a2), .force_mute(!audio_mmcm_locked || fault_a2 || unsupported_a2 || (engine_a2 && engine_trip)),
    .gain_ramp_step(output_gain_ramp_step_a2),
    .dac_left_q23(legacy_dac_left), .dac_right_q23(legacy_dac_right), .saturated(saturated)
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
  assign audio_rx_frame_tick = audio_active_rst_n && bclk_fall_en && !lrclk && bit_pos == 0;
  wire signed [23:0] dac_tx_left_q23, dac_tx_right_q23;

  // DAC source mux (Stage C addition, fixed from the first draft): WAV
  // playback must NOT bypass mute/fault gating the way a straight
  // wav_mode_a2 ? playback_left/right : dac_left/right mux would -- that
  // would let a WAV file play through even while muted out of reset, or
  // while the clock is unlocked/faulted, breaking this project's
  // established "silent until software explicitly opts in" discipline
  // specifically for the WAV leg. Force silence under the exact same
  // condition audio_output_stage's own force_mute input already uses.
  // Gain/limiter/ramp on WAV playback itself is out of scope for this
  // pass (WAV files are expected pre-normalized) -- a possible future
  // enhancement, not a safety requirement the way mute/fault gating is.
  wire wav_force_silence = !audio_mmcm_locked || fault_a2 || output_mute_a2;
  wire signed [23:0] dac_source_left_q23 =
      wav_mode_a2 ? (wav_force_silence ? 24'sd0 : playback_left_q23) : dac_left_q23;
  wire signed [23:0] dac_source_right_q23 =
      wav_mode_a2 ? (wav_force_silence ? 24'sd0 : playback_right_q23) : dac_right_q23;

  audio_dac_cdc_upsample #(.DW(24)) dac_cdc_upsample_i (
    .wr_clk(audio_clk), .wr_rst_n(audio_active_rst_n),
    .wr_left(dac_source_left_q23), .wr_right(dac_source_right_q23), .wr_valid(audio_rx_frame_tick),
    .rd_clk(audio_clk_tx), .rd_rst_n(audio_active_rst_n_tx), .frame_tick(dac_tx_frame_tick),
    .rd_left(dac_tx_left_q23), .rd_right(dac_tx_right_q23),
    .fifo_overflow(dac_cdc_overflow), .fifo_underflow(dac_cdc_underflow)
  );

  // Snapshot the exact command offered to the DAC CDC at its RX frame tick.
  // Paired with the just-completed ADC frame, consumed one audio clock later.
  // Includes CDC/serializer/converter/acoustic delay in command-to-mic response.
  always_ff @(posedge audio_clk or negedge audio_active_rst_n) begin
    if (!audio_active_rst_n) trace_dac_command <= 0;
    else if (audio_rx_frame_tick) trace_dac_command <= dac_source_left_q23;
  end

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
