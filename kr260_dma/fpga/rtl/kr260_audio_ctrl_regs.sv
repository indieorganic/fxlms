`timescale 1ns/1ps

// Minimal AXI4-Lite control register bank for the KR260 UIO-driven audio
// playback/record port. Deliberately much smaller than the zu15mini
// project's axi_control_regs.sv: no FxLMS core, no coefficient loading, no
// gain/limiter/mode-select -- this design has exactly one playback path and
// one record path, always active once enabled, so there is nothing for a
// MODE register to select between.
//
// Offsets:
//   0x00 SCRATCH        read/write, reset value 0
//   0x04 VERSION        read-only, 0x4b523630 ("KR60")
//   0x08 DMA_RESET      read/write bit 0, active high (mirrors zu15mini's
//        dma_sw_reset, feeding a dma_reset_ctrl instance)
//   0x0c AUDIO_ENABLE   read/write bit 0: enables audio_clk_gen/i2s_rx/i2s_tx,
//        kept separate from REPLAY/RECORD_ENABLE so the audio clock domain
//        can be brought up and its lock confirmed first (same reasoning as
//        zu15mini's own AUDIO_ENABLE)
//   0x10 AUDIO_STATUS   read-only, sticky until written (any write clears
//        all sticky bits): bit 0 audio_clk_locked (live, not sticky),
//        bit 1 playback_fifo_overflow, bit 2 playback_fifo_underflow,
//        bit 3 record_fifo_overflow, bit 4 record_fifo_underflow
//   0x14 REPLAY_ENABLE  read/write bit 0: gates the playback datapath
//   0x18 RECORD_ENABLE  read/write bit 0: gates the record datapath
module kr260_audio_ctrl_regs #(
  parameter int unsigned AXI_ADDR_WIDTH = 40,
  parameter logic [31:0] VERSION_VALUE = 32'h4b52_3630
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

  output logic [31:0] scratch,
  output logic        dma_sw_reset,
  output logic        audio_enable,
  input  logic        audio_clk_locked,
  input  logic        playback_fifo_overflow,
  input  logic        playback_fifo_underflow,
  input  logic        record_fifo_overflow,
  input  logic        record_fifo_underflow,
  output logic        replay_enable,
  output logic        record_enable
);

  logic playback_overflow_sticky, playback_underflow_sticky;
  logic record_overflow_sticky, record_underflow_sticky;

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

  // AWPROT/ARPROT intentionally unused, same rationale as axi_control_regs.sv.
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
      audio_enable <= 1'b0;
      replay_enable <= 1'b0;
      record_enable <= 1'b0;
      playback_overflow_sticky  <= 1'b0;
      playback_underflow_sticky <= 1'b0;
      record_overflow_sticky    <= 1'b0;
      record_underflow_sticky   <= 1'b0;
    end else begin
      if (playback_fifo_overflow)  playback_overflow_sticky  <= 1'b1;
      if (playback_fifo_underflow) playback_underflow_sticky <= 1'b1;
      if (record_fifo_overflow)    record_overflow_sticky    <= 1'b1;
      if (record_fifo_underflow)   record_underflow_sticky   <= 1'b1;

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
          6'h00: for (int b = 0; b < 4; b++) if (write_strb[b]) scratch[b*8 +: 8] <= write_data[b*8 +: 8];
          6'h02: if (write_strb[0]) dma_sw_reset <= write_data[0];
          6'h03: if (write_strb[0]) audio_enable <= write_data[0];
          6'h04: begin
            playback_overflow_sticky  <= 1'b0;
            playback_underflow_sticky <= 1'b0;
            record_overflow_sticky    <= 1'b0;
            record_underflow_sticky   <= 1'b0;
          end
          6'h05: if (write_strb[0]) replay_enable <= write_data[0];
          6'h06: if (write_strb[0]) record_enable <= write_data[0];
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
          6'h00: s_axi_rdata <= scratch;
          6'h01: s_axi_rdata <= VERSION_VALUE;
          6'h02: s_axi_rdata <= {31'b0, dma_sw_reset};
          6'h03: s_axi_rdata <= {31'b0, audio_enable};
          6'h04: s_axi_rdata <= {27'b0, record_underflow_sticky, record_overflow_sticky,
                                  playback_underflow_sticky, playback_overflow_sticky,
                                  audio_clk_locked};
          6'h05: s_axi_rdata <= {31'b0, replay_enable};
          6'h06: s_axi_rdata <= {31'b0, record_enable};
          default: s_axi_rdata <= 32'b0;
        endcase
        s_axi_rvalid <= 1'b1;
      end else if (s_axi_rvalid && s_axi_rready) begin
        s_axi_rvalid <= 1'b0;
      end
    end
  end

endmodule
