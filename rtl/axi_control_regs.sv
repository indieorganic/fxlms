`timescale 1ns/1ps

// Standalone AXI4-Lite control register bank.
//
// Base address is decoded by the PS/PL SmartConnect. Register offsets are:
//   0x00 SCRATCH   read/write, reset value 0
//   0x04 VERSION   read-only, 0x46584c31 ("FXL1")
//   0x08 DMA_RESET read/write bit 0, active high
//   0x0c REPLAY_ENABLE read/write bit 0
//   0x10 REPLAY_STATUS read-only: bit 0 busy, bit 1 sample accepted
//   0x14 COEF_ADDR write: set the shat load-address counter, read: current value
//   0x18 COEF_DATA write: commit shat[COEF_ADDR] = data[23:0], then COEF_ADDR++
//   0x1c DPLANT_COEF_ADDR write: set the digital-plant (secondary-path
//        model) s_test load-address counter, read: current value
//   0x20 DPLANT_COEF_DATA write: commit s_test[DPLANT_COEF_ADDR] =
//        data[23:0], then DPLANT_COEF_ADDR++
//   0x24 MODE read/write bits [1:0]: 0 = Phase 3 replay, 1 = Phase 4
//        digital closed loop, 2 = Phase 5 live I2S (selects which
//        wrapper's stream is connected to the shared DMA in fpga_top, and
//        which wrapper's request bundle fxlms_core_arbiter routes to the
//        one shared FxLMS core), 3 = WAV playback to I2S TX
//   0x28 AUDIO_ENABLE read/write bit 0: enables audio_clk_gen/i2s_rx/tx,
//        kept separate from MODE/REPLAY_ENABLE so the clock domain can be
//        brought up and its lock confirmed before selecting MODE=2
//   0x2c AUDIO_STATUS read-only, sticky until written (any write clears
//        all bits): bit 0 audio_clk_locked (live, not sticky), bit 1 ADC
//        FIFO overflow, bit 2 ADC FIFO underflow, bit 3 DAC FIFO
//        overflow, bit 4 DAC FIFO underflow, bit 5 WAV playback FIFO
//        overflow, bit 6 WAV playback FIFO underflow (MODE=3 only)
//   0x30 AUDIO_CTRL read/write: bit 0 input channel swap, bit 1
//        reference-channel sign invert, bit 2 error-channel sign invert
//   0x34 OUTPUT_GAIN read/write: Q1.23 signed multiplier applied ahead of
//        the limiter (bits [23:0])
//   0x38 OUTPUT_CTRL read/write: bit 0 mute (highest priority, reset
//        default 1), bits [15:8] gain-ramp step per sample
//   0x3c LIMITER_THRESHOLD read/write: Q1.23 unsigned clamp level (bits
//        [23:0])
//   0x40 RECORD_ENABLE read/write bit 0: arms DMA capture of the live
//        y[n]/e[n] stream
//   0x44 ADC_FRAME_COUNT read-only, free-running, any write clears
//   0x48 DAC_FRAME_COUNT read-only, free-running, any write clears
//   0x4c SATURATION_COUNT read-only, free-running, any write clears
//   0x50 CAPTURE_DROP_COUNT read-only passthrough from
//        fxlms_live_stream's recording-tap drop counter (not clearable
//        from this register bank in this revision)
//   0x54 ADC_PEAK read-only: free-running peak |sample| magnitude on the
//        reference/error microphone input since audio_enable was last
//        asserted (peak_meter.sv resets with the synchronized
//        audio_enable, not on a separate clear pulse)
//   0x58 DAC_PEAK read-only: same as ADC_PEAK, for the DAC output
//   0x78 RECORD_SOURCE read/write bit 0: 0 = {e,y} tap, 1 = raw I2S RX
//        {right,left} samples
//   0x7c LOOPBACK_CTRL read/write: bit 0 enables live RX-to-TX loopback in
//        MODE=3, bit 1 selects error/right RX (0 selects reference/left)
//   0x80 LOOPBACK_VOLUME read/write bits [3:0]: retained for register-map
//        compatibility; the current direct RX-to-TX loopback bypasses volume
//        scaling, so this field has no effect on the audio datapath.
module axi_control_regs #(
  parameter int unsigned AXI_ADDR_WIDTH = 40,
  parameter int unsigned COEF_ADDR_WIDTH = 10,
  parameter logic [31:0] VERSION_VALUE = 32'h4658_4c31
) (
  input  logic                      s_axi_aclk,
  input  logic                      s_axi_aresetn,
  input  logic [AXI_ADDR_WIDTH-1:0] s_axi_awaddr,
  input  logic [2:0]                s_axi_awprot,
  input  logic                      s_axi_awvalid,
  output logic                      s_axi_awready,
  input  logic [31:0]               s_axi_wdata,
  input  logic [3:0]                s_axi_wstrb,
  input  logic                      s_axi_wvalid,
  output logic                      s_axi_wready,
  output logic [1:0]                s_axi_bresp,
  output logic                      s_axi_bvalid,
  input  logic                      s_axi_bready,
  input  logic [AXI_ADDR_WIDTH-1:0] s_axi_araddr,
  input  logic [2:0]                s_axi_arprot,
  input  logic                      s_axi_arvalid,
  output logic                      s_axi_arready,
  output logic [31:0]               s_axi_rdata,
  output logic [1:0]                s_axi_rresp,
  output logic                      s_axi_rvalid,
  input  logic                      s_axi_rready,
  output logic [31:0]               scratch,
  output logic                      dma_sw_reset,
  output logic                      replay_enable,
  input logic                       replay_busy,
  input logic                       replay_sample_valid,
  output logic                      coef_load,
  output logic [COEF_ADDR_WIDTH-1:0] coef_load_addr,
  output logic signed [23:0]        coef_load_data,
  output logic                      dplant_coef_load,
  output logic [COEF_ADDR_WIDTH-1:0] dplant_coef_load_addr,
  output logic signed [23:0]        dplant_coef_load_data,
  output logic [1:0]                mode,

  // Phase 5.
  output logic                      audio_enable,
  input  logic                      audio_clk_locked,
  input  logic                      adc_fifo_overflow,
  input  logic                      adc_fifo_underflow,
  input  logic                      dac_fifo_overflow,
  input  logic                      dac_fifo_underflow,
  input  logic                      playback_fifo_overflow,
  input  logic                      playback_fifo_underflow,
  output logic                      audio_ch_swap,
  output logic                      audio_ref_invert,
  output logic                      audio_err_invert,
  output logic signed [23:0]        output_gain_q23,
  output logic                      output_mute,
  output logic [7:0]                output_gain_ramp_step,
  output logic [23:0]               limiter_threshold_q23,
  output logic                      record_enable,
  output logic                      record_source_raw,
  output logic                      loopback_enable,
  output logic                      loopback_error_select,
  output logic [3:0]                loopback_volume,
  input  logic                      adc_frame_pulse,
  input  logic                      dac_frame_pulse,
  input  logic                      saturation_pulse,
  input  logic [31:0]               capture_drop_count,
  input  logic [23:0]               adc_peak_q23,
  input  logic [23:0]               dac_peak_q23,
  // 0x5c ID_ENABLE (configure while replay disabled), 0x60 ID completed
  // samples, 0x64 shat read address, 0x68 signed Q23 read data (idle only).
  output logic id_enable,
  input logic [31:0] id_completed,
  output logic [COEF_ADDR_WIDTH-1:0] shat_read_addr,
  input logic signed [23:0] shat_read_data,
  output logic [31:0] watchdog_cycles,
  output logic heartbeat,
  input logic [3:0] live_faults
);

  logic [COEF_ADDR_WIDTH-1:0] coef_addr_q;
  logic [COEF_ADDR_WIDTH-1:0] dplant_coef_addr_q;
  logic [31:0] adc_frame_count_q, dac_frame_count_q, saturation_count_q;
  logic adc_fifo_overflow_sticky, adc_fifo_underflow_sticky;
  logic dac_fifo_overflow_sticky, dac_fifo_underflow_sticky;
  logic playback_fifo_overflow_sticky, playback_fifo_underflow_sticky;

  logic [AXI_ADDR_WIDTH-1:0] awaddr_q;
  logic [31:0]               wdata_q;
  logic [3:0]                wstrb_q;
  logic                      aw_pending;
  logic                      w_pending;

  wire aw_take = s_axi_awvalid && s_axi_awready;
  wire w_take  = s_axi_wvalid  && s_axi_wready;
  wire write_complete = !s_axi_bvalid &&
                        (aw_pending || aw_take) &&
                        (w_pending  || w_take);
  wire [AXI_ADDR_WIDTH-1:0] write_addr = aw_pending ? awaddr_q : s_axi_awaddr;
  wire [31:0] write_data = w_pending ? wdata_q : s_axi_wdata;
  wire [3:0]  write_strb = w_pending ? wstrb_q : s_axi_wstrb;

  assign s_axi_awready = !aw_pending && !s_axi_bvalid;
  assign s_axi_wready  = !w_pending  && !s_axi_bvalid;
  assign s_axi_bresp   = 2'b00;
  assign s_axi_arready = !s_axi_rvalid;
  assign s_axi_rresp   = 2'b00;

  // AWPROT and ARPROT are intentionally unused: all registers are accessible
  // through the memory permissions selected by the PS MMU mapping.
  wire unused_prot = ^{s_axi_awprot, s_axi_arprot};

  always_ff @(posedge s_axi_aclk or negedge s_axi_aresetn) begin
    if (!s_axi_aresetn) begin
      awaddr_q     <= '0;
      wdata_q      <= '0;
      wstrb_q      <= '0;
      aw_pending   <= 1'b0;
      w_pending    <= 1'b0;
      s_axi_bvalid <= 1'b0;
      scratch      <= '0;
      dma_sw_reset <= 1'b0;
      replay_enable <= 1'b1;
      coef_addr_q    <= '0;
      coef_load      <= 1'b0;
      coef_load_addr <= '0;
      coef_load_data <= '0;
      dplant_coef_addr_q    <= '0;
      dplant_coef_load      <= 1'b0;
      dplant_coef_load_addr <= '0;
      dplant_coef_load_data <= '0;
      mode <= 2'b11;
      id_enable<=0; shat_read_addr<=0; watchdog_cycles<=0; heartbeat<=0;

      audio_enable      <= 1'b0;
      audio_ch_swap     <= 1'b0;
      audio_ref_invert  <= 1'b0;
      audio_err_invert  <= 1'b0;
      output_gain_q23   <= '0;
      output_mute       <= 1'b1; // safety default: muted until software configures it
      output_gain_ramp_step <= 8'd1;
      limiter_threshold_q23 <= 24'hFFFFFF;
      record_enable     <= 1'b0;
      record_source_raw <= 1'b0;
      loopback_enable   <= 1'b1;
      loopback_error_select <= 1'b0;
      loopback_volume   <= 4'hF;
      adc_frame_count_q <= '0;
      dac_frame_count_q <= '0;
      saturation_count_q <= '0;
      adc_fifo_overflow_sticky  <= 1'b0;
      adc_fifo_underflow_sticky <= 1'b0;
      dac_fifo_overflow_sticky  <= 1'b0;
      dac_fifo_underflow_sticky <= 1'b0;
      playback_fifo_overflow_sticky  <= 1'b0;
      playback_fifo_underflow_sticky <= 1'b0;
    end else begin
      heartbeat <= 1'b0;
      coef_load <= 1'b0;
      dplant_coef_load <= 1'b0;

      // Free-running counters and sticky fault latches -- driven every
      // cycle by their pulse inputs, independent of any AXI transaction,
      // and only reset by an explicit write to their own register (below)
      // or by audio_enable (for the sticky FIFO fault bits, since those
      // only mean something while audio is running).
      if (adc_frame_pulse) adc_frame_count_q <= adc_frame_count_q + 1'b1;
      if (dac_frame_pulse) dac_frame_count_q <= dac_frame_count_q + 1'b1;
      if (saturation_pulse) saturation_count_q <= saturation_count_q + 1'b1;
      if (adc_fifo_overflow)  adc_fifo_overflow_sticky  <= 1'b1;
      if (adc_fifo_underflow) adc_fifo_underflow_sticky <= 1'b1;
      if (dac_fifo_overflow)  dac_fifo_overflow_sticky  <= 1'b1;
      if (dac_fifo_underflow) dac_fifo_underflow_sticky <= 1'b1;
      if (playback_fifo_overflow)  playback_fifo_overflow_sticky  <= 1'b1;
      if (playback_fifo_underflow) playback_fifo_underflow_sticky <= 1'b1;

      if (aw_take) begin
        awaddr_q   <= s_axi_awaddr;
        aw_pending <= 1'b1;
      end
      if (w_take) begin
        wdata_q   <= s_axi_wdata;
        wstrb_q   <= s_axi_wstrb;
        w_pending <= 1'b1;
      end

      if (write_complete) begin
        aw_pending   <= 1'b0;
        w_pending    <= 1'b0;
        s_axi_bvalid <= 1'b1;
        case (write_addr[7:2])
          5'h00: begin
            for (int byte_index = 0; byte_index < 4; byte_index++)
              if (write_strb[byte_index])
                scratch[byte_index*8 +: 8] <= write_data[byte_index*8 +: 8];
          end
          5'h02: if (write_strb[0]) dma_sw_reset <= write_data[0];
          5'h03: if (write_strb[0]) replay_enable <= write_data[0];
          5'h05: coef_addr_q <= write_data[COEF_ADDR_WIDTH-1:0];
          5'h06: begin
            coef_load_addr <= coef_addr_q;
            coef_load_data <= write_data[23:0];
            coef_load      <= 1'b1;
            coef_addr_q    <= coef_addr_q + 1'b1;
          end
          5'h07: dplant_coef_addr_q <= write_data[COEF_ADDR_WIDTH-1:0];
          5'h08: begin
            dplant_coef_load_addr <= dplant_coef_addr_q;
            dplant_coef_load_data <= write_data[23:0];
            dplant_coef_load      <= 1'b1;
            dplant_coef_addr_q    <= dplant_coef_addr_q + 1'b1;
          end
          5'h09: if (write_strb[0]) mode <= write_data[1:0];
          5'h0A: if (write_strb[0]) audio_enable <= write_data[0];
          5'h0B: begin
            adc_fifo_overflow_sticky  <= 1'b0;
            adc_fifo_underflow_sticky <= 1'b0;
            dac_fifo_overflow_sticky  <= 1'b0;
            dac_fifo_underflow_sticky <= 1'b0;
            playback_fifo_overflow_sticky  <= 1'b0;
            playback_fifo_underflow_sticky <= 1'b0;
          end
          5'h0C: if (write_strb[0]) begin
            audio_ch_swap    <= write_data[0];
            audio_ref_invert <= write_data[1];
            audio_err_invert <= write_data[2];
          end
          5'h0D: begin
            for (int byte_index = 0; byte_index < 3; byte_index++)
              if (write_strb[byte_index])
                output_gain_q23[byte_index*8 +: 8] <= write_data[byte_index*8 +: 8];
          end
          5'h0E: begin
            if (write_strb[0]) output_mute <= write_data[0];
            if (write_strb[1]) output_gain_ramp_step <= write_data[15:8];
          end
          5'h0F: begin
            for (int byte_index = 0; byte_index < 3; byte_index++)
              if (write_strb[byte_index])
                limiter_threshold_q23[byte_index*8 +: 8] <= write_data[byte_index*8 +: 8];
          end
          5'h10: if (write_strb[0]) record_enable <= write_data[0];
          5'h1e: if (write_strb[0]) record_source_raw <= write_data[0];
          5'h1f: if (write_strb[0]) begin
            loopback_enable <= write_data[0];
            loopback_error_select <= write_data[1];
          end
          6'h20: if (write_strb[0]) loopback_volume <= write_data[3:0];
          5'h11: adc_frame_count_q <= '0;
          5'h12: dac_frame_count_q <= '0;
          5'h13: saturation_count_q <= '0;
          5'h17: if(write_strb[0] && !replay_enable && !replay_busy) id_enable<=write_data[0];
          5'h19: shat_read_addr<=write_data[COEF_ADDR_WIDTH-1:0];
          5'h1b: for(int b=0;b<4;b++) if(write_strb[b]) watchdog_cycles[b*8+:8]<=write_data[b*8+:8];
          5'h1c: if(write_strb[0]) heartbeat<=1;
          default: ;
        endcase
      end else if (s_axi_bvalid && s_axi_bready) begin
        s_axi_bvalid <= 1'b0;
      end
    end
  end

  always_ff @(posedge s_axi_aclk or negedge s_axi_aresetn) begin
    if (!s_axi_aresetn) begin
      s_axi_rdata  <= '0;
      s_axi_rvalid <= 1'b0;
    end else begin
      if (s_axi_arvalid && s_axi_arready) begin
        case (s_axi_araddr[7:2])
          5'h00: s_axi_rdata <= scratch;
          5'h01: s_axi_rdata <= VERSION_VALUE;
          5'h02: s_axi_rdata <= {31'b0, dma_sw_reset};
          5'h03: s_axi_rdata <= {31'b0, replay_enable};
          5'h04: s_axi_rdata <= {30'b0, replay_sample_valid, replay_busy};
          5'h05: s_axi_rdata <= {{(32-COEF_ADDR_WIDTH){1'b0}}, coef_addr_q};
          5'h07: s_axi_rdata <= {{(32-COEF_ADDR_WIDTH){1'b0}}, dplant_coef_addr_q};
          5'h09: s_axi_rdata <= {30'b0, mode};
          5'h0A: s_axi_rdata <= {31'b0, audio_enable};
          5'h0B: s_axi_rdata <= {25'b0, playback_fifo_underflow_sticky, playback_fifo_overflow_sticky,
                                  dac_fifo_underflow_sticky, dac_fifo_overflow_sticky,
                                  adc_fifo_underflow_sticky, adc_fifo_overflow_sticky, audio_clk_locked};
          5'h0C: s_axi_rdata <= {29'b0, audio_err_invert, audio_ref_invert, audio_ch_swap};
          5'h0D: s_axi_rdata <= {{8{output_gain_q23[23]}}, output_gain_q23};
          5'h0E: s_axi_rdata <= {16'b0, output_gain_ramp_step, 7'b0, output_mute};
          5'h0F: s_axi_rdata <= {8'b0, limiter_threshold_q23};
          5'h10: s_axi_rdata <= {31'b0, record_enable};
          5'h1e: s_axi_rdata <= {31'b0, record_source_raw};
          5'h1f: s_axi_rdata <= {30'b0, loopback_error_select, loopback_enable};
          6'h20: s_axi_rdata <= {28'b0, loopback_volume};
          5'h11: s_axi_rdata <= adc_frame_count_q;
          5'h12: s_axi_rdata <= dac_frame_count_q;
          5'h13: s_axi_rdata <= saturation_count_q;
          5'h14: s_axi_rdata <= capture_drop_count;
          5'h15: s_axi_rdata <= {8'b0, adc_peak_q23};
          5'h16: s_axi_rdata <= {8'b0, dac_peak_q23};
          5'h17: s_axi_rdata <= {31'd0,id_enable};
          5'h18: s_axi_rdata <= id_completed;
          5'h19: s_axi_rdata <= shat_read_addr;
          5'h1a: s_axi_rdata <= {{8{shat_read_data[23]}},shat_read_data};
          5'h1b: s_axi_rdata <= watchdog_cycles;
          5'h1d: s_axi_rdata <= {28'd0,live_faults};
          default: s_axi_rdata <= 32'b0;
        endcase
        s_axi_rvalid <= 1'b1;
      end else if (s_axi_rvalid && s_axi_rready) begin
        s_axi_rvalid <= 1'b0;
      end
    end
  end

endmodule
