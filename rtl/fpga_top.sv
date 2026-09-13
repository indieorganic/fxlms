
`timescale 1ns/1ps
`define FPGA
module fpga_top (
    //------------------------------------------------------------------
    // Board clock & reset
    //------------------------------------------------------------------

    input  logic        RESET_BTN_n,     // Active-LOW push-button reset
    input  logic        PL_CLK_P,       // X6 100 MHz differential PL clock
    input  logic        PL_CLK_N,


    //------------------------------------------------------------------
    // Board LEDs / GPIOs (expansion AHB peripherals)
    //------------------------------------------------------------------
    output  wire    [3:0]  LED,

    //------------------------------------------------------------------
    // Pmod I2S2 (Phase 5) -- pins already constrained in
    // fpga/audio_dma/audio_dma.srcs/constrs_1/new/fpga_top.xdc
    //------------------------------------------------------------------
    output logic i2s_dac_mclk,
    output logic i2s_dac_lrclk,
    output logic i2s_dac_bclk,
    output logic i2s_dac_sdata,

    output logic i2s_adc_mclk,
    output logic i2s_adc_lrclk,
    output logic i2s_adc_bclk,
    input  logic i2s_adc_sdata
);

 wire record_enable, record_source_raw, loopback_enable, loopback_error_select, audio_clk_locked_pl, adc_frame_pulse;
 wire        pl_clk;
 wire        pl_resetn;
 wire        audio_ref_clk;
 wire        dma_base_resetn;
 wire        dma_sw_reset;
 wire        replay_enable;
 wire        replay_busy;
 wire        replay_sample_valid;
 wire        coef_load;
 wire [9:0]  coef_load_addr;
 wire signed [23:0] coef_load_data;
 wire        dplant_coef_load;
 wire [9:0]  dplant_coef_load_addr;
 wire signed [23:0] dplant_coef_load_data;
 wire [1:0]  mode;
 wire        dma_resetn;
 wire [39:0] ctrl_axi_awaddr;
 wire [2:0]  ctrl_axi_awprot;
 wire        ctrl_axi_awvalid;
 wire        ctrl_axi_awready;
 wire [31:0] ctrl_axi_wdata;
 wire [3:0]  ctrl_axi_wstrb;
 wire        ctrl_axi_wvalid;
 wire        ctrl_axi_wready;
 wire [1:0]  ctrl_axi_bresp;
 wire        ctrl_axi_bvalid;
 wire        ctrl_axi_bready;
 wire [39:0] ctrl_axi_araddr;
 wire [2:0]  ctrl_axi_arprot;
 wire        ctrl_axi_arvalid;
 wire        ctrl_axi_arready;
 wire [31:0] ctrl_axi_rdata;
 wire [1:0]  ctrl_axi_rresp;
 wire        ctrl_axi_rvalid;
 wire        ctrl_axi_rready;
 wire [31:0] scratch_reg;
 wire [63:0] dma_mm2s_tdata;
 wire [7:0]  dma_mm2s_tkeep;
 wire        dma_mm2s_tlast;
 wire        dma_mm2s_tvalid;
 wire        dma_mm2s_tready;
 wire [63:0] dma_s2mm_tdata;
 wire [7:0]  dma_s2mm_tkeep;
 wire        dma_s2mm_tlast;
 wire        dma_s2mm_tvalid;
 wire        dma_s2mm_tready;

 //-------------------------------------------------------------------------
 // Phase 5: audio clock domain
 //-------------------------------------------------------------------------
 wire audio_clk;
 wire audio_clk_tx;
 wire audio_mmcm_locked;

 // X6 is the board's 100 MHz differential PL oscillator (PL_CLK_P/N).
 // Buffer it locally and use it only for the audio MMCM; AXI/PS logic keeps
 // using the existing design_1 pl_clk domain.
`ifdef SYNTHESIS
 IBUFDS #(.DIFF_TERM("FALSE"), .IBUF_LOW_PWR("TRUE")) audio_ref_ibufds_i (
   .I(PL_CLK_P), .IB(PL_CLK_N), .O(audio_ref_clk)
 );
`else
 // Xcelium does not link the Vivado UNISIM primitive library in this flow;
 // the BFM drives the positive leg with the same 100 MHz waveform.
 assign audio_ref_clk = PL_CLK_P;
`endif

 audio_mmcm audio_mmcm_i (
   .audio_ref_clk(audio_ref_clk), .pl_resetn(pl_resetn),
   .audio_clk_rx(audio_clk),
   .audio_clk_tx(audio_clk_tx),
   .locked(audio_mmcm_locked)
 );

 // Reset synchronizer: asynchronous assert (from dma_resetn, any domain),
 // synchronous de-assert into the audio_clk domain -- the same pattern
 // used for every other reset in this design, just crossing into a
 // genuinely different clock domain this time (see
 // docs/phase5_i2s_codec_plan.md's clocking section for why that's
 // unavoidable here).
 logic audio_rst_n_sync1, audio_rst_n_sync2;
 always_ff @(posedge audio_clk or negedge dma_resetn) begin
   if (!dma_resetn) begin
     audio_rst_n_sync1 <= 1'b0;
     audio_rst_n_sync2 <= 1'b0;
   end else begin
     audio_rst_n_sync1 <= 1'b1;
     audio_rst_n_sync2 <= audio_rst_n_sync1;
   end
 end
 wire audio_rst_n = audio_rst_n_sync2;

 // audio_enable (software, pl_clk domain) synchronized into audio_clk --
 // a slowly-changing control bit, safe with a plain 2-flop sync (see
 // fxlms_live_stream.sv's header comment on the CDC direction/latency
 // tradeoffs already accepted for this class of signal in this design).
 wire audio_enable;
 logic audio_enable_sync1, audio_enable_sync2;
 always_ff @(posedge audio_clk or negedge audio_rst_n) begin
   if (!audio_rst_n) begin
     audio_enable_sync1 <= 1'b0;
     audio_enable_sync2 <= 1'b0;
   end else begin
     audio_enable_sync1 <= audio_enable;
     audio_enable_sync2 <= audio_enable_sync1;
   end
 end
 // audio_clk_gen/i2s_rx/i2s_tx only start counting once software has
 // explicitly asserted AUDIO_ENABLE, independent of MODE -- lets the
 // clock domain be brought up and its lock confirmed (connection plan
 // section 12.2's clock-only test) before ever selecting MODE=2.
 wire audio_active_rst_n = audio_rst_n && audio_enable_sync2;

 // TX domain reset synchronizer, mirroring the RX one above but chained
 // off audio_clk_tx -- audio_clk and audio_clk_tx are genuinely
 // asynchronous to each other (independent MMCMs), so each domain needs
 // its own synchronizer fed from the same async source (dma_resetn),
 // never the other domain's already-synchronized output.
 logic audio_rst_n_tx_sync1, audio_rst_n_tx_sync2;
 always_ff @(posedge audio_clk_tx or negedge dma_resetn) begin
   if (!dma_resetn) begin
     audio_rst_n_tx_sync1 <= 1'b0;
     audio_rst_n_tx_sync2 <= 1'b0;
   end else begin
     audio_rst_n_tx_sync1 <= 1'b1;
     audio_rst_n_tx_sync2 <= audio_rst_n_tx_sync1;
   end
 end
 wire audio_rst_n_tx = audio_rst_n_tx_sync2;

 // audio_enable synchronized into audio_clk_tx -- a second, independent
 // 2-flop sync from the same pl_clk-domain source used for the RX sync
 // above (fanning one slowly-changing signal out to two synchronizers is
 // safe; reusing the RX domain's already-synchronized copy would not be).
 logic audio_enable_tx_sync1, audio_enable_tx_sync2;
 always_ff @(posedge audio_clk_tx or negedge audio_rst_n_tx) begin
   if (!audio_rst_n_tx) begin
     audio_enable_tx_sync1 <= 1'b0;
     audio_enable_tx_sync2 <= 1'b0;
   end else begin
     audio_enable_tx_sync1 <= audio_enable;
     audio_enable_tx_sync2 <= audio_enable_tx_sync1;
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


 wire signed [23:0] adc_left_q23, adc_right_q23;
 wire adc_frame_valid;

 i2s_rx #(.DW(24)) i2s_rx_i (
   .audio_clk(audio_clk), .audio_rst_n(audio_active_rst_n),
   .lrclk(lrclk), .bclk_rise_en(bclk_rise_en), .bit_pos(bit_pos),
   .sdata(i2s_adc_sdata),
   .adc_left_q23(adc_left_q23), .adc_right_q23(adc_right_q23), .frame_valid(adc_frame_valid)
 );

 wire signed [23:0] dac_left_q23, dac_right_q23;
 wire signed [23:0] playback_left_q23, playback_right_q23;
 wire playback_sample_valid, playback_fifo_overflow, playback_fifo_underflow;

 // Channel swap / sign invert (AUDIO_CTRL), applied between i2s_rx and the
 // FxLMS live wrapper -- per-cable-wiring correction, not part of the
 // bit-exact FxLMS datapath itself.
 wire audio_ch_swap, audio_ref_invert, audio_err_invert;
 wire signed [23:0] adc_ref_raw = audio_ch_swap ? adc_right_q23 : adc_left_q23;
 wire signed [23:0] adc_err_raw = audio_ch_swap ? adc_left_q23  : adc_right_q23;
 wire signed [23:0] adc_ref_q23 = audio_ref_invert ? -adc_ref_raw : adc_ref_raw;
 wire signed [23:0] adc_err_q23 = audio_err_invert ? -adc_err_raw : adc_err_raw;

 // loopback_active (MODE=3 with LOOPBACK_CTRL enabled) no longer flows
 // through this RX-domain mux/the audio_dac_cdc_upsample CDC below --
 // it is instead handled entirely by the standalone 44.1kHz
 // i2s2_axis_engine path further down, which
 // takes over the physical I2S pins directly (see the pin mux after
 // i2s_tx_i). loopback_active is kept here only to drive that pin mux.
 wire loopback_active = replay_enable && (mode == 2'd3) && loopback_enable;
 wire playback_active = replay_enable && (mode == 2'd3) && !loopback_enable;
 wire signed [23:0] dac_rx_left_q23 = (playback_active && playback_sample_valid) ? playback_left_q23 : dac_left_q23;
 wire signed [23:0] dac_rx_right_q23 = (playback_active && playback_sample_valid) ? playback_right_q23 : dac_right_q23;

 // RX frame boundary: pushes the current dac_rx_left/right_q23 pair into
 // the CDC once per RX (~24kHz) frame.
 wire audio_rx_frame_tick = audio_active_rst_n && bclk_fall_en && !lrclk && bit_pos == 0;
 // TX frame boundary: pops (or holds, if none queued) once per TX
 // (~48kHz) frame -- exactly 2x the RX push rate, so each RX sample is
 // naturally held across two TX frames (see audio_dac_cdc_upsample.sv).
 wire dac_tx_frame_tick = audio_active_rst_n_tx && bclk_fall_en_tx && !lrclk_tx && bit_pos_tx == 0;

 wire signed [23:0] dac_tx_left_q23, dac_tx_right_q23;
 wire dac_cdc_overflow, dac_cdc_underflow;
 audio_dac_cdc_upsample #(.DW(24)) dac_cdc_upsample_i (
   .wr_clk(audio_clk), .wr_rst_n(audio_active_rst_n),
   .wr_left(dac_rx_left_q23), .wr_right(dac_rx_right_q23), .wr_valid(audio_rx_frame_tick),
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

 //-------------------------------------------------------------------------
 // LOOPBACK_CTRL (MODE=3, loopback_enable): standalone 44.1kHz I2S engine
 // ported from Digilent's Pmod-I2S2 Arty-A7-100
 // reference design (Pmod-I2S2/arty-a7-100/proj/proj/.../hdl/{axis_i2s2,
 // axis_i2s2}.v) rather than routed through the RX/TX dual-domain path
 // above -- see i2s2_axis_engine.sv's header comments. Free-runs independently
 // of MODE/AUDIO_ENABLE (like the reference design, which has no such
 // gating); MODE/LOOPBACK_CTRL only select whether its output actually
 // reaches the physical pins, via the mux below.
 //-------------------------------------------------------------------------
 wire axis_clk;
 wire clk_wiz_loopback_locked;

 // Fed from the existing pl_clk (80MHz, already active and locked at
 // boot) rather than a second PS fabric clock: enabling an additional PS
 // clock output (e.g. PL1) is a PS-level configuration applied by the
 // boot firmware (FSBL/PMU firmware in BOOT.BIN) from the hardware
 // description, not something a new PL bitstream alone can turn on --
 // an earlier version of this design tried exactly that (a new pl_clk1)
 // and it never actually toggled on hardware since BOOT.BIN's FSBL
 // predated the change, leaving axis_clk permanently dead (no locked
 // MMCM, engine held in reset, no I2S activity at all on the physical
 // pins in loopback mode). D=7/M=95.125/O=48.125 from 80MHz gives
 // ~22.589981MHz, matching 512*44.1kHz (22.5792MHz) to about the same
 // accuracy as the Digilent reference design's own ~22.591MHz off a
 // 100MHz input.
 clk_wiz_loopback clk_wiz_loopback_inst (
   .axis_clk(axis_clk),
   .resetn(pl_resetn),
   .locked(clk_wiz_loopback_locked),
   .clk_in1(pl_clk)
 );

 logic axis_rst_n_sync1, axis_rst_n_sync2;
 always_ff @(posedge axis_clk or negedge dma_resetn) begin
   if (!dma_resetn) begin
     axis_rst_n_sync1 <= 1'b0;
     axis_rst_n_sync2 <= 1'b0;
   end else begin
     axis_rst_n_sync1 <= 1'b1;
     axis_rst_n_sync2 <= axis_rst_n_sync1;
   end
 end
 wire axis_resetn = axis_rst_n_sync2 && clk_wiz_loopback_locked;

 // 24-bit wires connected to i2s2_axis_engine_i's 32-bit AXIS ports below,
 // exactly as the reference design's own top.v does (the engine's upper 8
 // bits are always zero -- see i2s2_axis_engine.sv -- so this is a plain
 // implicit truncation/zero-extension at the port boundary, not a real
 // mismatch).
 wire [23:0] loop_rx_axis_data, loop_tx_axis_data;
 wire loop_rx_axis_valid, loop_rx_axis_ready, loop_rx_axis_last;
 wire loop_tx_axis_valid, loop_tx_axis_ready, loop_tx_axis_last;
 wire loop_tx_mclk, loop_tx_lrck, loop_tx_sclk, loop_tx_sdout;
 wire loop_rx_mclk, loop_rx_lrck, loop_rx_sclk;

 i2s2_axis_engine i2s2_axis_engine_i (
   .axis_clk(axis_clk),
   .axis_resetn(axis_resetn),

   .tx_axis_s_data(loop_tx_axis_data),
   .tx_axis_s_valid(loop_tx_axis_valid),
   .tx_axis_s_ready(loop_tx_axis_ready),
   .tx_axis_s_last(loop_tx_axis_last),

   .rx_axis_m_data(loop_rx_axis_data),
   .rx_axis_m_valid(loop_rx_axis_valid),
   .rx_axis_m_ready(loop_rx_axis_ready),
   .rx_axis_m_last(loop_rx_axis_last),

   .tx_mclk(loop_tx_mclk), .tx_lrck(loop_tx_lrck), .tx_sclk(loop_tx_sclk), .tx_sdout(loop_tx_sdout),
   .rx_mclk(loop_rx_mclk), .rx_lrck(loop_rx_lrck), .rx_sclk(loop_rx_sclk), .rx_sdin(i2s_adc_sdata)
 );

 // The loopback stream is intentionally a direct wire path: preserve both
 // 24-bit words and their TLAST markers exactly, with no volume scaling.
 // The engine places valid samples in bits [23:0] of its 32-bit AXIS words;
 // these 24-bit connections therefore retain the complete sample unchanged.
 assign loop_tx_axis_data  = loop_rx_axis_data;
 assign loop_tx_axis_valid = loop_rx_axis_valid;
 assign loop_tx_axis_last  = loop_rx_axis_last;
 assign loop_rx_axis_ready = loop_tx_axis_ready;

 // Physical pin mux: LOOPBACK_CTRL takes over both I2S pin sets with the
 // engine above; otherwise the RX/TX dual-domain path drives them as
 // before (docs/zu15mini_fl1010_pmod_i2s2_connection_plan.md section 5).
 // A plain combinational select switching between two live, physically
 // distinct clock sources can glitch for one edge at the instant MODE
 // changes -- acceptable for an infrequent control-plane transition, not
 // for the steady-state clocks themselves.
 assign i2s_dac_mclk  = loopback_active ? loop_tx_mclk  : mclk_tx;
 assign i2s_dac_lrclk = loopback_active ? loop_tx_lrck  : lrclk_tx;
 assign i2s_dac_bclk  = loopback_active ? loop_tx_sclk  : bclk_tx;
 assign i2s_dac_sdata = loopback_active ? loop_tx_sdout : i2s_tx_sdata;
 assign i2s_adc_mclk  = loopback_active ? loop_rx_mclk  : mclk;
 assign i2s_adc_lrclk = loopback_active ? loop_rx_lrck  : lrclk;
 assign i2s_adc_bclk  = loopback_active ? loop_rx_sclk  : bclk;

 //-------------------------------------------------------------------------
 // Shared FxLMS core (Phase 5: "shared core via mux" -- see
 // fxlms_core_arbiter.sv's header comment for why this is safe across the
 // three mutually-exclusive, MODE-selected wrappers below).
 //-------------------------------------------------------------------------
 wire p3_sample_tick, p4_sample_tick, p5_sample_tick;
 wire p3_start_anc,   p4_start_anc,   p5_start_anc;
 wire signed [23:0] p3_x_in, p4_x_in, p5_x_in;
 wire signed [23:0] p3_err_in, p4_err_in, p5_err_in;
 wire p3_err_valid, p4_err_valid, p5_err_valid;
 wire core_idle;
 wire p5_start_id, core_id_done, id_enable;
 wire signed [23:0] p5_probe_in, p5_mic_in, shat_read_data;
 wire [9:0] shat_read_addr;
 wire [31:0] id_completed;

 wire signed [23:0] core_y_out;
 wire core_y_valid;

 fxlms_core_arbiter #(.DW(24), .PATH_LEN(750), .CTRL_LEN(1050)) core_arb_i (
   .clk(pl_clk), .rst_n(dma_resetn), .mode(mode),
   .load_shat(coef_load), .shat_load_addr(coef_load_addr), .shat_load_data(coef_load_data),
   .p3_sample_tick(p3_sample_tick), .p4_sample_tick(p4_sample_tick), .p5_sample_tick(p5_sample_tick),
   .p3_start_anc(p3_start_anc),     .p4_start_anc(p4_start_anc),     .p5_start_anc(p5_start_anc),
   .p3_x_in(p3_x_in), .p4_x_in(p4_x_in), .p5_x_in(p5_x_in),
   .p3_err_in(p3_err_in), .p4_err_in(p4_err_in), .p5_err_in(p5_err_in),
   .p3_err_valid(p3_err_valid), .p4_err_valid(p4_err_valid), .p5_err_valid(p5_err_valid),
   .p5_start_id(p5_start_id), .p5_probe_in(p5_probe_in), .p5_mic_in(p5_mic_in),
   .shat_read_addr(shat_read_addr), .shat_read_data(shat_read_data), .id_done(core_id_done),
   .idle(core_idle), .y_out(core_y_out), .y_valid(core_y_valid)
 );

 // Stream router: mode (from axi_control_regs) selects which wrapper's
 // AXI-stream is actually connected to the shared DMA. The inactive
 // wrapper always sees s_tvalid=0 on its input and m_tready=0 on its
 // output, so it stays idle regardless of what its own loopback-mode
 // s_tready/m_tvalid happen to read as. MODE=2 (Phase 5 live) has no use
 // for the MM2S (DDR->PL) direction at all -- audio is paced by LRCLK,
 // not DMA -- so dma_mm2s_tready is simply held low in that mode; S2MM
 // (PL->DDR) instead carries fxlms_live_stream's optional recording tap.
 wire        p3_s_tready, p4_s_tready, p6_s_tready;
 wire [63:0] p3_m_tdata, p4_m_tdata, p5_m_tdata;
 wire [7:0]  p3_m_tkeep, p4_m_tkeep, p5_m_tkeep;
 wire        p3_m_tlast, p4_m_tlast, p5_m_tlast;
 wire        p3_m_tvalid, p4_m_tvalid, p5_m_tvalid;
 wire        p5_m_tready;
 wire        p3_busy, p4_busy, p5_busy;
 wire        p3_sample_valid, p4_sample_valid, p5_sample_valid;

 assign dma_mm2s_tready = (mode == 2'd3) ? (loopback_enable ? 1'b0 : p6_s_tready) : (mode == 2'd2) ? 1'b0 : (mode == 2'd1) ? p4_s_tready : p3_s_tready;
 assign dma_s2mm_tdata  = (mode == 2'd2) ? p5_m_tdata   : (mode == 2'd1) ? p4_m_tdata  : p3_m_tdata;
 assign dma_s2mm_tkeep  = (mode == 2'd2) ? p5_m_tkeep   : (mode == 2'd1) ? p4_m_tkeep  : p3_m_tkeep;
 assign dma_s2mm_tlast  = (mode == 2'd2) ? p5_m_tlast   : (mode == 2'd1) ? p4_m_tlast  : p3_m_tlast;
 assign dma_s2mm_tvalid = (mode == 2'd2) ? (p5_m_tvalid && record_enable) : (mode == 2'd1) ? p4_m_tvalid : p3_m_tvalid;
 assign p5_m_tready = (mode == 2'd2) ? dma_s2mm_tready : 1'b0;
 assign replay_busy         = (mode == 2'd2) ? p5_busy         : (mode == 2'd1) ? p4_busy         : p3_busy;
 assign replay_sample_valid = (mode == 2'd2) ? p5_sample_valid : (mode == 2'd1) ? p4_sample_valid : p3_sample_valid;

 wire playback_frame_tick = audio_rx_frame_tick;
 i2s_playback_stream #(.DW(24)) phase5_playback_i (
   .clk(pl_clk), .rst_n(dma_resetn), .enable(playback_active),
   .s_tdata(dma_mm2s_tdata), .s_tvalid(dma_mm2s_tvalid && playback_active),
   .s_tready(p6_s_tready), .audio_clk(audio_clk), .audio_rst_n(audio_active_rst_n),
   .frame_tick(playback_frame_tick), .sample_left(playback_left_q23),
   .sample_right(playback_right_q23), .sample_valid(playback_sample_valid),
   .fifo_overflow(playback_fifo_overflow), .fifo_underflow(playback_fifo_underflow)
 );

 // playback_fifo_overflow is on the CDC FIFO's write side, clocked by
 // pl_clk (same domain as axi_control_regs below), so it needs no further
 // sync. playback_fifo_underflow is on the read side, clocked by
 // audio_clk -- 2-flop synchronize it into pl_clk before latching it,
 // mirroring fxlms_live_stream.sv's adc_overflow_p1/p2 pattern.
 logic playback_underflow_p1, playback_underflow_p2;
 always_ff @(posedge pl_clk or negedge dma_resetn) begin
   if (!dma_resetn) begin playback_underflow_p1 <= 1'b0; playback_underflow_p2 <= 1'b0; end
   else begin playback_underflow_p1 <= playback_fifo_underflow; playback_underflow_p2 <= playback_underflow_p1; end
 end

 design_1 design_1_i (
   .M_AXIS_MM2S_tdata  (dma_mm2s_tdata),
   .M_AXIS_MM2S_tkeep  (dma_mm2s_tkeep),
   .M_AXIS_MM2S_tlast  (dma_mm2s_tlast),
   .M_AXIS_MM2S_tvalid (dma_mm2s_tvalid),
   .M_AXIS_MM2S_tready (dma_mm2s_tready),
   .M_AXI_CTRL_araddr  (ctrl_axi_araddr),
   .M_AXI_CTRL_arprot  (ctrl_axi_arprot),
   .M_AXI_CTRL_arready (ctrl_axi_arready),
   .M_AXI_CTRL_arvalid (ctrl_axi_arvalid),
   .M_AXI_CTRL_awaddr  (ctrl_axi_awaddr),
   .M_AXI_CTRL_awprot  (ctrl_axi_awprot),
   .M_AXI_CTRL_awready (ctrl_axi_awready),
   .M_AXI_CTRL_awvalid (ctrl_axi_awvalid),
   .M_AXI_CTRL_bready  (ctrl_axi_bready),
   .M_AXI_CTRL_bresp   (ctrl_axi_bresp),
   .M_AXI_CTRL_bvalid  (ctrl_axi_bvalid),
   .M_AXI_CTRL_rdata   (ctrl_axi_rdata),
   .M_AXI_CTRL_rready  (ctrl_axi_rready),
   .M_AXI_CTRL_rresp   (ctrl_axi_rresp),
   .M_AXI_CTRL_rvalid  (ctrl_axi_rvalid),
   .M_AXI_CTRL_wdata   (ctrl_axi_wdata),
   .M_AXI_CTRL_wready  (ctrl_axi_wready),
   .M_AXI_CTRL_wstrb   (ctrl_axi_wstrb),
   .M_AXI_CTRL_wvalid  (ctrl_axi_wvalid),
   .S_AXIS_S2MM_tdata  (dma_s2mm_tdata),
   .S_AXIS_S2MM_tkeep  (dma_s2mm_tkeep),
   .S_AXIS_S2MM_tlast  (dma_s2mm_tlast),
   .S_AXIS_S2MM_tvalid (dma_s2mm_tvalid),
   .S_AXIS_S2MM_tready (dma_s2mm_tready),
   .dma_base_resetn    (dma_base_resetn),
   .dma_resetn         (dma_resetn),
   .pl_clk             (pl_clk),
   .pl_resetn          (pl_resetn)
 );

 //-------------------------------------------------------------------------
 // Phase 5 diagnostics: fault-pulse CDC into pl_clk, gain/mute CDC into
 // audio_clk, and peak meters. See axi_control_regs.sv's header comment
 // for the accepted CDC rigor tradeoff on this diagnostic-only surface
 // (as opposed to the audio DATA path, which goes through audio_cdc_fifo's
 // fully Gray-coded crossing).
 //-------------------------------------------------------------------------
 wire adc_fifo_overflow, adc_fifo_underflow, dac_fifo_overflow, dac_fifo_underflow;
 wire [31:0] capture_drop_count;

 wire [31:0] watchdog_cycles;
 wire heartbeat;
 wire [3:0] live_faults;
 wire live_enabled=replay_enable && mode==2;
 logic fault_a1,fault_a2;
 audio_fault_monitor live_fault_monitor_i(
   .clk(pl_clk),.rst_n(dma_resetn),.enable(live_enabled),.clock_locked(audio_clk_locked_pl),
   .frame_pulse(adc_frame_pulse),.sample_tick(p5_sample_tick),.core_idle(core_idle),
   // dac_cdc_overflow/underflow (the RX->TX upsample CDC below) are
   // deliberately NOT included here: like playback_fifo_underflow, a
   // startup-only transient underflow is expected while the FIFO first
   // fills (see audio_dac_cdc_upsample.sv), and this monitor's fault latch
   // is sticky with no startup grace period, unlike axi_control_regs.sv's
   // ordinary (non-sticky-into-a-hard-fault) overflow/underflow reporting.
   .fifo_fault(adc_fifo_overflow || adc_fifo_underflow || dac_fifo_overflow || dac_fifo_underflow),
   .watchdog_cycles(watchdog_cycles),.heartbeat(heartbeat),.faults(live_faults));
 always_ff @(posedge audio_clk or negedge audio_rst_n) begin
   if(!audio_rst_n) begin fault_a1<=1;fault_a2<=1;end
   else begin fault_a1<=!live_enabled || (|live_faults);fault_a2<=fault_a1;end
 end


 wire signed [23:0] output_gain_q23;
 wire output_mute;
 wire [7:0] output_gain_ramp_step;
 wire [23:0] limiter_threshold_q23;

 logic signed [23:0] output_gain_q23_a1, output_gain_q23_a2;
 logic output_mute_a1, output_mute_a2;
 logic [7:0] output_gain_ramp_step_a1, output_gain_ramp_step_a2;
 logic [23:0] limiter_threshold_q23_a1, limiter_threshold_q23_a2;
 always_ff @(posedge audio_clk or negedge audio_rst_n) begin
   if (!audio_rst_n) begin
     output_gain_q23_a1 <= '0; output_gain_q23_a2 <= '0;
     output_mute_a1 <= 1'b1; output_mute_a2 <= 1'b1;
     output_gain_ramp_step_a1 <= '0; output_gain_ramp_step_a2 <= '0;
     limiter_threshold_q23_a1 <= '0; limiter_threshold_q23_a2 <= '0;
   end else begin
     output_gain_q23_a1 <= output_gain_q23; output_gain_q23_a2 <= output_gain_q23_a1;
     output_mute_a1 <= output_mute; output_mute_a2 <= output_mute_a1;
     output_gain_ramp_step_a1 <= output_gain_ramp_step; output_gain_ramp_step_a2 <= output_gain_ramp_step_a1;
     limiter_threshold_q23_a1 <= limiter_threshold_q23; limiter_threshold_q23_a2 <= limiter_threshold_q23_a1;
   end
 end

 wire signed [23:0] y_out_audio;
 wire y_out_audio_valid;
 wire saturated;

 audio_output_stage #(.DW(24)) audio_output_stage_i (
   .audio_clk(audio_clk), .audio_rst_n(audio_active_rst_n),
   .y_in(y_out_audio), .y_in_valid(y_out_audio_valid),
   .gain_q23(output_gain_q23_a2), .limiter_threshold_q23(limiter_threshold_q23_a2),
   .mute(output_mute_a2), .force_mute(!audio_mmcm_locked || fault_a2),
   .gain_ramp_step(output_gain_ramp_step_a2),
   .dac_left_q23(dac_left_q23), .dac_right_q23(dac_right_q23), .saturated(saturated)
 );

 // Saturation pulse: audio_clk domain, pl_clk faster -- same safe-direction
 // 2-flop sync fxlms_live_stream.sv already uses for its own FIFO fault
 // pulses.
 logic saturation_pulse_sync1, saturation_pulse_sync2, saturation_pulse_previous;
 always_ff @(posedge pl_clk or negedge dma_resetn) begin
   if (!dma_resetn) begin
     saturation_pulse_sync1 <= 1'b0;
     saturation_pulse_sync2 <= 1'b0; saturation_pulse_previous <= 1'b0;
   end else begin
     saturation_pulse_sync1 <= saturated;
     saturation_pulse_sync2 <= saturation_pulse_sync1;
     saturation_pulse_previous <= saturation_pulse_sync2;
   end
 end
 wire saturation_pulse = saturation_pulse_sync2 && !saturation_pulse_previous;

 // adc_frame_pulse/dac_frame_pulse for AUDIO_STATUS's frame counters:
 // Synchronize then edge-detect: an audio-clock pulse spans several PL
 // clocks. Count physical DAC frames, including muted frames.
 logic adc_frame_pulse_sync1, adc_frame_pulse_sync2;
 logic dac_frame_pulse_sync1, dac_frame_pulse_sync2;
 logic adc_frame_previous, dac_frame_previous;
 wire dac_frame_event = dac_tx_frame_tick;
 always_ff @(posedge pl_clk or negedge dma_resetn) begin
   if (!dma_resetn) begin
     adc_frame_pulse_sync1 <= 1'b0; adc_frame_pulse_sync2 <= 1'b0;
     dac_frame_pulse_sync1 <= 1'b0; dac_frame_pulse_sync2 <= 1'b0;
     adc_frame_previous <= 0; dac_frame_previous <= 0;
   end else begin
     adc_frame_pulse_sync1 <= adc_frame_valid; adc_frame_pulse_sync2 <= adc_frame_pulse_sync1;
     dac_frame_pulse_sync1 <= dac_frame_event; dac_frame_pulse_sync2 <= dac_frame_pulse_sync1;
     adc_frame_previous <= adc_frame_pulse_sync2; dac_frame_previous <= dac_frame_pulse_sync2;
   end
 end
 assign adc_frame_pulse = adc_frame_pulse_sync2 && !adc_frame_previous;
 wire dac_frame_pulse = dac_frame_pulse_sync2 && !dac_frame_previous;

 wire [23:0] adc_peak_q23_audio, dac_peak_q23_audio;
 peak_meter #(.DW(24)) adc_peak_i (
   .clk(audio_clk), .rst_n(audio_active_rst_n),
   .sample_in(adc_ref_q23), .sample_valid(adc_frame_valid), .peak_q23(adc_peak_q23_audio)
 );
 peak_meter #(.DW(24)) dac_peak_i (
   .clk(audio_clk), .rst_n(audio_active_rst_n),
   .sample_in(dac_left_q23), .sample_valid(y_out_audio_valid), .peak_q23(dac_peak_q23_audio)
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
 wire [23:0] adc_peak_q23 = adc_peak_q23_sync2;
 wire [23:0] dac_peak_q23 = dac_peak_q23_sync2;


 logic audio_clk_locked_sync1, audio_clk_locked_sync2;
 always_ff @(posedge pl_clk or negedge dma_resetn) begin
   if (!dma_resetn) begin
     audio_clk_locked_sync1 <= 1'b0; audio_clk_locked_sync2 <= 1'b0;
   end else begin
     audio_clk_locked_sync1 <= audio_mmcm_locked; audio_clk_locked_sync2 <= audio_clk_locked_sync1;
   end
 end
 assign audio_clk_locked_pl = audio_clk_locked_sync2;

 axi_control_regs phase2_control_regs_i (
   .s_axi_aclk    (pl_clk),
   .s_axi_aresetn (dma_base_resetn),
   .s_axi_awaddr  (ctrl_axi_awaddr),
   .s_axi_awprot  (ctrl_axi_awprot),
   .s_axi_awvalid (ctrl_axi_awvalid),
   .s_axi_awready (ctrl_axi_awready),
   .s_axi_wdata   (ctrl_axi_wdata),
   .s_axi_wstrb   (ctrl_axi_wstrb),
   .s_axi_wvalid  (ctrl_axi_wvalid),
   .s_axi_wready  (ctrl_axi_wready),
   .s_axi_bresp   (ctrl_axi_bresp),
   .s_axi_bvalid  (ctrl_axi_bvalid),
   .s_axi_bready  (ctrl_axi_bready),
   .s_axi_araddr  (ctrl_axi_araddr),
   .s_axi_arprot  (ctrl_axi_arprot),
   .s_axi_arvalid (ctrl_axi_arvalid),
   .s_axi_arready (ctrl_axi_arready),
   .s_axi_rdata   (ctrl_axi_rdata),
   .s_axi_rresp   (ctrl_axi_rresp),
   .s_axi_rvalid  (ctrl_axi_rvalid),
   .s_axi_rready  (ctrl_axi_rready),
   .scratch       (scratch_reg),
   .dma_sw_reset  (dma_sw_reset),
   .replay_enable (replay_enable),
   .replay_busy   (replay_busy),
   .replay_sample_valid (replay_sample_valid),
   .coef_load      (coef_load),
   .coef_load_addr (coef_load_addr),
   .coef_load_data (coef_load_data),
   .dplant_coef_load      (dplant_coef_load),
   .dplant_coef_load_addr (dplant_coef_load_addr),
   .dplant_coef_load_data (dplant_coef_load_data),
   .mode           (mode),
   .audio_enable(audio_enable), .audio_clk_locked(audio_clk_locked_pl),
   .adc_fifo_overflow(adc_fifo_overflow), .adc_fifo_underflow(adc_fifo_underflow),
   .dac_fifo_overflow(dac_fifo_overflow), .dac_fifo_underflow(dac_fifo_underflow),
   .playback_fifo_overflow(playback_fifo_overflow), .playback_fifo_underflow(playback_underflow_p2),
   .audio_ch_swap(audio_ch_swap), .audio_ref_invert(audio_ref_invert), .audio_err_invert(audio_err_invert),
   .output_gain_q23(output_gain_q23), .output_mute(output_mute),
   .output_gain_ramp_step(output_gain_ramp_step), .limiter_threshold_q23(limiter_threshold_q23),
   .watchdog_cycles(watchdog_cycles), .heartbeat(heartbeat), .live_faults(live_faults),
   .id_enable(id_enable), .id_completed(id_completed),
   .shat_read_addr(shat_read_addr), .shat_read_data(shat_read_data),
   .record_enable(record_enable),
   .record_source_raw(record_source_raw),
   .loopback_enable(loopback_enable), .loopback_error_select(loopback_error_select),
   .adc_frame_pulse(adc_frame_pulse), .dac_frame_pulse(dac_frame_pulse), .saturation_pulse(saturation_pulse),
   .capture_drop_count(capture_drop_count), .adc_peak_q23(adc_peak_q23), .dac_peak_q23(dac_peak_q23)
 );

 dma_reset_ctrl phase2_dma_reset_i (
   .clk         (pl_clk),
   .base_resetn (dma_base_resetn),
   .reset_btn_n (RESET_BTN_n),
   .sw_reset    (dma_sw_reset),
   .dma_resetn  (dma_resetn)
 );

 // Phase 3: open-loop replay. Only actually driven when mode==0; the
 // router above holds this wrapper's input tvalid low and its output
 // tready low whenever mode!=0, so it idles harmlessly regardless of what
 // its own enable-gated s_tready/m_tvalid read as.
 fxlms_replay_stream phase3_replay_i (
   .clk(pl_clk), .rst_n(dma_resetn), .enable(replay_enable && (mode == 2'd0)),
   .s_tdata(dma_mm2s_tdata), .s_tkeep(dma_mm2s_tkeep), .s_tlast(dma_mm2s_tlast),
   .s_tvalid(dma_mm2s_tvalid && (mode == 2'd0)), .s_tready(p3_s_tready),
   .m_tdata(p3_m_tdata), .m_tkeep(p3_m_tkeep), .m_tlast(p3_m_tlast),
   .m_tvalid(p3_m_tvalid), .m_tready(dma_s2mm_tready && (mode == 2'd0)),
   .busy(p3_busy), .sample_valid(p3_sample_valid),
   .core_sample_tick(p3_sample_tick), .core_start_anc(p3_start_anc),
   .core_x_in(p3_x_in), .core_err_in(p3_err_in), .core_err_valid(p3_err_valid),
   .core_idle(core_idle), .core_y_out(core_y_out), .core_y_valid(core_y_valid)
 );

 // Phase 4: digital closed loop. Mirror image of the Phase 3 gating above,
 // selected by mode==1.
 fxlms_closed_loop_stream phase4_closed_loop_i (
   .clk(pl_clk), .rst_n(dma_resetn), .enable(replay_enable && (mode == 2'd1)),
   .s_tdata(dma_mm2s_tdata), .s_tkeep(dma_mm2s_tkeep), .s_tlast(dma_mm2s_tlast),
   .s_tvalid(dma_mm2s_tvalid && (mode == 2'd1)), .s_tready(p4_s_tready),
   .m_tdata(p4_m_tdata), .m_tkeep(p4_m_tkeep), .m_tlast(p4_m_tlast),
   .m_tvalid(p4_m_tvalid), .m_tready(dma_s2mm_tready && (mode == 2'd1)),
   .busy(p4_busy), .sample_valid(p4_sample_valid),
   .dplant_coef_load(dplant_coef_load), .dplant_coef_load_addr(dplant_coef_load_addr),
   .dplant_coef_load_data(dplant_coef_load_data),
   .core_sample_tick(p4_sample_tick), .core_start_anc(p4_start_anc),
   .core_x_in(p4_x_in), .core_err_in(p4_err_in), .core_err_valid(p4_err_valid),
   .core_idle(core_idle), .core_y_out(core_y_out), .core_y_valid(core_y_valid)
 );

 // Phase 5: live I2S closed loop, selected by mode==2. Not DMA-paced (see
 // fxlms_live_stream.sv) -- enable simply follows mode selection, same as
 // Phase 3/4, but the audio-domain side additionally requires
 // audio_active_rst_n (AUDIO_ENABLE) to actually be producing ADC frames
 // in the first place.
 fxlms_live_stream #(.DW(24), .PATH_LEN(750), .CTRL_LEN(1050)) phase5_live_i (
   .clk(pl_clk), .rst_n(dma_resetn), .enable(replay_enable && (mode == 2'd2)),
   .audio_clk(audio_clk), .audio_rst_n(audio_active_rst_n),
   .adc_left_q23(adc_ref_q23), .adc_right_q23(adc_err_q23), .adc_frame_valid(adc_frame_valid),
   .y_out_audio(y_out_audio), .y_out_audio_valid(y_out_audio_valid),
   .m_tdata(p5_m_tdata), .m_tkeep(p5_m_tkeep), .m_tlast(p5_m_tlast),
   .m_tvalid(p5_m_tvalid), .m_tready(p5_m_tready && record_enable),
   .capture_drop_count(capture_drop_count),
   .busy(p5_busy), .sample_valid(p5_sample_valid),
   .adc_fifo_overflow(adc_fifo_overflow), .adc_fifo_underflow(adc_fifo_underflow),
   .dac_fifo_overflow(dac_fifo_overflow), .dac_fifo_underflow(dac_fifo_underflow),
   .id_enable(id_enable), .record_source_raw(record_source_raw), .core_id_done(core_id_done), .core_start_id(p5_start_id),
   .core_probe_in(p5_probe_in), .core_mic_in(p5_mic_in), .id_completed(id_completed),
   .core_sample_tick(p5_sample_tick), .core_start_anc(p5_start_anc),
   .core_x_in(p5_x_in), .core_err_in(p5_err_in), .core_err_valid(p5_err_valid),
   .core_idle(core_idle), .core_y_out(core_y_out), .core_y_valid(core_y_valid)
 );



 wire clk;
 assign clk = pl_clk;

 reg [24:0] clk_div;
  always_ff @(posedge clk) begin
    if (~RESET_BTN_n) clk_div <=25'h0;
    else clk_div <= clk_div + 1'b1;
  end


 assign LED = {dma_sw_reset, clk_div[24], RESET_BTN_n, pl_resetn} ;

endmodule
