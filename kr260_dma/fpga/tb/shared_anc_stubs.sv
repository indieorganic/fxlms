// Simulation only: PS/DMA and clock outputs are forced by tb_shared_anc_top.
module kria_axil_kit
   (M00_ACLK_0,
    M00_ARESETN_0,
    M_AXIS_MM2S_tdata,
    M_AXIS_MM2S_tkeep,
    M_AXIS_MM2S_tlast,
    M_AXIS_MM2S_tready,
    M_AXIS_MM2S_tvalid,
    S_AXIS_S2MM_tdata,
    S_AXIS_S2MM_tkeep,
    S_AXIS_S2MM_tlast,
    S_AXIS_S2MM_tready,
    S_AXIS_S2MM_tvalid,
    adc_fifo_overflow,
    adc_fifo_underflow,
    adc_peak_q23,
    audio_ch_swap,
    audio_clk_locked,
    audio_enable,
    audio_err_invert,
    audio_ref_invert,
    busy,
    capture_drop_count,
    core_idle,
    dac_fifo_overflow,
    dac_fifo_underflow,
    dac_peak_q23,
    dma_sw_reset,
    dplant_coef_load,
    dplant_coef_load_addr,
    dplant_coef_load_data,
    err_input_gain_q16,
    fan_en_b,
    heartbeat,
    id_completed,
    id_enable,
    limiter_threshold_q23,
    live_faults,
    load_shat,
    loopback_enable,
    loopback_error_select,
    mode,
    output_gain_q23,
    output_gain_ramp_step,
    output_mute,
    p4_d_in,
    p4_e_out,
    p4_result_count,
    p4_sample_commit,
    p4_x_in,
    p4_y_out,
    pl_clk,
    pl_resetn,
    playback_fifo_overflow,
    playback_fifo_underflow,
    record_fifo_overflow,
    record_fifo_underflow,
    record_source_raw,
    ref_input_gain_q16,
    shat_load_addr,
    shat_load_data,
    shat_read_addr,
    shat_read_data,
    watchdog_cycles,
    wav_fabric_reset,
    wav_record_enable,
    wav_record_frames,
    wav_replay_enable);

    input M00_ACLK_0;
    input M00_ARESETN_0;
     output [63:0]M_AXIS_MM2S_tdata;
   output [7:0]M_AXIS_MM2S_tkeep;
   output M_AXIS_MM2S_tlast;
   input M_AXIS_MM2S_tready;
   output M_AXIS_MM2S_tvalid;
     input [63:0]S_AXIS_S2MM_tdata;
   input [7:0]S_AXIS_S2MM_tkeep;
   input S_AXIS_S2MM_tlast;
   output S_AXIS_S2MM_tready;
   input S_AXIS_S2MM_tvalid;
  input adc_fifo_overflow;
  input adc_fifo_underflow;
  input [23:0]adc_peak_q23;
  output audio_ch_swap;
  input audio_clk_locked;
  output audio_enable;
  output audio_err_invert;
  output audio_ref_invert;
  input busy;
  input [31:0]capture_drop_count;
  input core_idle;
  input dac_fifo_overflow;
  input dac_fifo_underflow;
  input [23:0]dac_peak_q23;
  output dma_sw_reset;
  output dplant_coef_load;
  output [9:0]dplant_coef_load_addr;
  output [23:0]dplant_coef_load_data;
  output [31:0]err_input_gain_q16;
  output [0:0]fan_en_b;
  output heartbeat;
  input [31:0]id_completed;
  output id_enable;
  output [23:0]limiter_threshold_q23;
  input [3:0]live_faults;
  output load_shat;
  output loopback_enable;
  output loopback_error_select;
  output [2:0]mode;
  output [23:0]output_gain_q23;
  output [7:0]output_gain_ramp_step;
  output output_mute;
  output [23:0]p4_d_in;
  input [23:0]p4_e_out;
  input [31:0]p4_result_count;
  output p4_sample_commit;
  output [23:0]p4_x_in;
  input [23:0]p4_y_out;
    output pl_clk;
    output pl_resetn;
  input playback_fifo_overflow;
  input playback_fifo_underflow;
  input record_fifo_overflow;
  input record_fifo_underflow;
  output record_source_raw;
  output [31:0]ref_input_gain_q16;
  output [9:0]shat_load_addr;
  output [23:0]shat_load_data;
  output [9:0]shat_read_addr;
  input [23:0]shat_read_data;
  output [31:0]watchdog_cycles;
  output wav_fabric_reset;
  output wav_record_enable;
  output [31:0]wav_record_frames;
  output wav_replay_enable;
endmodule
module clk_wiz_audio(input clk_in1,resetn,output audio_clk,audio_clk_tx,locked); endmodule
