`timescale 1ns/1ps

module anc_pcm_dma_axi64 #(
  parameter int AXI_ADDR_W = 32,
  parameter int AXI_ID_W   = 4,
  parameter int BURST_MAX  = 16
)(
  input  logic                  aclk,
  input  logic                  aresetn,

  input  logic [31:0]           s_axil_awaddr,
  input  logic                  s_axil_awvalid,
  output logic                  s_axil_awready,
  input  logic [31:0]           s_axil_wdata,
  input  logic [3:0]            s_axil_wstrb,
  input  logic                  s_axil_wvalid,
  output logic                  s_axil_wready,
  output logic [1:0]            s_axil_bresp,
  output logic                  s_axil_bvalid,
  input  logic                  s_axil_bready,
  input  logic [31:0]           s_axil_araddr,
  input  logic                  s_axil_arvalid,
  output logic                  s_axil_arready,
  output logic [31:0]           s_axil_rdata,
  output logic [1:0]            s_axil_rresp,
  output logic                  s_axil_rvalid,
  input  logic                  s_axil_rready,

  output logic [AXI_ID_W-1:0]   m_axi_rd_arid,
  output logic [AXI_ADDR_W-1:0] m_axi_rd_araddr,
  output logic [7:0]            m_axi_rd_arlen,
  output logic [2:0]            m_axi_rd_arsize,
  output logic [1:0]            m_axi_rd_arburst,
  output logic                  m_axi_rd_arvalid,
  input  logic                  m_axi_rd_arready,
  input  logic [AXI_ID_W-1:0]   m_axi_rd_rid,
  input  logic [63:0]           m_axi_rd_rdata,
  input  logic [1:0]            m_axi_rd_rresp,
  input  logic                  m_axi_rd_rlast,
  input  logic                  m_axi_rd_rvalid,
  output logic                  m_axi_rd_rready,

  output logic [AXI_ID_W-1:0]   m_axi_wr_awid,
  output logic [AXI_ADDR_W-1:0] m_axi_wr_awaddr,
  output logic [7:0]            m_axi_wr_awlen,
  output logic [2:0]            m_axi_wr_awsize,
  output logic [1:0]            m_axi_wr_awburst,
  output logic                  m_axi_wr_awvalid,
  input  logic                  m_axi_wr_awready,
  output logic [63:0]           m_axi_wr_wdata,
  output logic [7:0]            m_axi_wr_wstrb,
  output logic                  m_axi_wr_wlast,
  output logic                  m_axi_wr_wvalid,
  input  logic                  m_axi_wr_wready,
  input  logic [AXI_ID_W-1:0]   m_axi_wr_bid,
  input  logic [1:0]            m_axi_wr_bresp,
  input  logic                  m_axi_wr_bvalid,
  output logic                  m_axi_wr_bready,

  output logic [63:0]           pcm_rx_data,
  output logic [31:0]           pcm_rx_left,
  output logic [31:0]           pcm_rx_right,
  output logic [23:0]           pcm_rx_left_24,
  output logic [23:0]           pcm_rx_right_24,
  output logic                  pcm_rx_valid,
  input  logic                  pcm_rx_ready,

  input  logic [63:0]           pcm_tx_data,
  input  logic                  pcm_tx_valid,
  output logic                  pcm_tx_ready,

  output logic                  irq
);

  localparam logic [31:0] A_VERSION       = 32'h000;
  localparam logic [31:0] A_CONTROL       = 32'h004;
  localparam logic [31:0] A_STATUS        = 32'h008;
  localparam logic [31:0] A_IRQ_ENABLE    = 32'h00c;
  localparam logic [31:0] A_IRQ_STATUS    = 32'h010;
  localparam logic [31:0] A_SRC_ADDR_LO   = 32'h014;
  localparam logic [31:0] A_SRC_ADDR_HI   = 32'h018;
  localparam logic [31:0] A_DST_ADDR_LO   = 32'h01c;
  localparam logic [31:0] A_DST_ADDR_HI   = 32'h020;
  localparam logic [31:0] A_FRAME_COUNT   = 32'h024;
  localparam logic [31:0] A_RD_FRAMES_LO  = 32'h028;
  localparam logic [31:0] A_RD_FRAMES_HI  = 32'h02c;
  localparam logic [31:0] A_WR_FRAMES_LO  = 32'h030;
  localparam logic [31:0] A_WR_FRAMES_HI  = 32'h034;
  localparam logic [31:0] A_RD_BYTES_LO   = 32'h038;
  localparam logic [31:0] A_RD_BYTES_HI   = 32'h03c;
  localparam logic [31:0] A_WR_BYTES_LO   = 32'h040;
  localparam logic [31:0] A_WR_BYTES_HI   = 32'h044;
  localparam logic [31:0] A_ERROR_CODE    = 32'h048;

  localparam logic [31:0] VERSION_VALUE   = 32'h5043_4d01;
  localparam logic [7:0]  ERR_NONE        = 8'h00;
  localparam logic [7:0]  ERR_BAD_DESC    = 8'h01;
  localparam logic [7:0]  ERR_RD_RESP     = 8'h10;
  localparam logic [7:0]  ERR_RD_LAST     = 8'h11;
  localparam logic [7:0]  ERR_WR_RESP     = 8'h20;

  typedef enum logic [1:0] {RD_IDLE, RD_AR, RD_R, RD_DONE} rd_state_t;
  typedef enum logic [2:0] {WR_IDLE, WR_AW, WR_W, WR_B, WR_DONE} wr_state_t;

  rd_state_t rd_state;
  wr_state_t wr_state;

  logic [63:0] src_addr_reg;
  logic [63:0] dst_addr_reg;
  logic [31:0] frame_count_reg;
  logic        irq_enable_reg;
  logic        irq_status_reg;
  logic        done_reg;
  logic        rd_error_reg;
  logic        wr_error_reg;
  logic [7:0]  rd_error_code_reg;
  logic [7:0]  wr_error_code_reg;
  logic        error_reg;
  logic [7:0]  error_code_reg;

  logic        start_rd_pulse;
  logic        start_wr_pulse;
  logic        start_both_pulse;
  logic        abort_pulse;
  logic        soft_reset_pulse;

  logic [AXI_ADDR_W-1:0] rd_addr;
  logic [AXI_ADDR_W-1:0] wr_addr;
  logic [31:0]           rd_remain;
  logic [31:0]           wr_remain;
  logic [7:0]            rd_burst_beats;
  logic [7:0]            wr_burst_beats;
  logic [7:0]            rd_beat_idx;
  logic [7:0]            wr_beat_idx;
  logic [63:0]           rd_frame_count;
  logic [63:0]           wr_frame_count;
  logic [63:0]           rd_byte_count;
  logic [63:0]           wr_byte_count;
  logic                  rd_done_reg;
  logic                  wr_done_reg;
  logic                  rd_busy;
  logic                  wr_busy;
  logic                  rd_start_req;
  logic                  wr_start_req;
  logic                  wr_data_pending;

  assign m_axi_rd_arid    = '0;
  assign m_axi_rd_arsize  = 3'd3;
  assign m_axi_rd_arburst = 2'b01;
  assign m_axi_wr_awid    = '0;
  assign m_axi_wr_awsize  = 3'd3;
  assign m_axi_wr_awburst = 2'b01;
  assign m_axi_wr_wstrb   = 8'hff;

  assign rd_busy = (rd_state != RD_IDLE) && (rd_state != RD_DONE);
  assign wr_busy = (wr_state != WR_IDLE) && (wr_state != WR_DONE);
  assign m_axi_rd_rready = (rd_state == RD_R) && (!pcm_rx_valid || pcm_rx_ready);
  assign pcm_rx_left     = pcm_rx_data[31:0];
  assign pcm_rx_right    = pcm_rx_data[63:32];
  assign pcm_rx_left_24  = pcm_rx_data[23:0];
  assign pcm_rx_right_24 = pcm_rx_data[55:32];
  assign pcm_tx_ready    = (wr_state == WR_W) && !wr_data_pending && (wr_remain != 32'd0);
  assign error_reg       = rd_error_reg || wr_error_reg;
  assign error_code_reg  = rd_error_reg ? rd_error_code_reg : (wr_error_reg ? wr_error_code_reg : ERR_NONE);
  assign irq             = irq_enable_reg && irq_status_reg;

  function automatic [7:0] burst_len(input logic [31:0] remain);
    begin
      if (remain > BURST_MAX[31:0]) burst_len = BURST_MAX[7:0];
      else                          burst_len = remain[7:0];
    end
  endfunction

  function automatic [31:0] merge_wstrb(
    input logic [31:0] old_data,
    input logic [31:0] new_data,
    input logic [3:0]  strb
  );
    begin
      merge_wstrb = old_data;
      if (strb[0]) merge_wstrb[7:0]   = new_data[7:0];
      if (strb[1]) merge_wstrb[15:8]  = new_data[15:8];
      if (strb[2]) merge_wstrb[23:16] = new_data[23:16];
      if (strb[3]) merge_wstrb[31:24] = new_data[31:24];
    end
  endfunction

  always_comb begin
    unique case (s_axil_araddr[7:0])
      A_VERSION[7:0]:      s_axil_rdata = VERSION_VALUE;
      A_CONTROL[7:0]:      s_axil_rdata = 32'h0;
      A_STATUS[7:0]:       s_axil_rdata = {16'h0, error_code_reg, 3'b000, irq_status_reg, error_reg, done_reg, wr_busy, rd_busy};
      A_IRQ_ENABLE[7:0]:   s_axil_rdata = {31'h0, irq_enable_reg};
      A_IRQ_STATUS[7:0]:   s_axil_rdata = {31'h0, irq_status_reg};
      A_SRC_ADDR_LO[7:0]:  s_axil_rdata = src_addr_reg[31:0];
      A_SRC_ADDR_HI[7:0]:  s_axil_rdata = src_addr_reg[63:32];
      A_DST_ADDR_LO[7:0]:  s_axil_rdata = dst_addr_reg[31:0];
      A_DST_ADDR_HI[7:0]:  s_axil_rdata = dst_addr_reg[63:32];
      A_FRAME_COUNT[7:0]:  s_axil_rdata = frame_count_reg;
      A_RD_FRAMES_LO[7:0]: s_axil_rdata = rd_frame_count[31:0];
      A_RD_FRAMES_HI[7:0]: s_axil_rdata = rd_frame_count[63:32];
      A_WR_FRAMES_LO[7:0]: s_axil_rdata = wr_frame_count[31:0];
      A_WR_FRAMES_HI[7:0]: s_axil_rdata = wr_frame_count[63:32];
      A_RD_BYTES_LO[7:0]:  s_axil_rdata = rd_byte_count[31:0];
      A_RD_BYTES_HI[7:0]:  s_axil_rdata = rd_byte_count[63:32];
      A_WR_BYTES_LO[7:0]:  s_axil_rdata = wr_byte_count[31:0];
      A_WR_BYTES_HI[7:0]:  s_axil_rdata = wr_byte_count[63:32];
      A_ERROR_CODE[7:0]:   s_axil_rdata = {24'h0, error_code_reg};
      default:             s_axil_rdata = 32'h0;
    endcase
  end

  always_ff @(posedge aclk or negedge aresetn) begin
    if (!aresetn) begin
      s_axil_awready  <= 1'b0;
      s_axil_wready   <= 1'b0;
      s_axil_bvalid   <= 1'b0;
      s_axil_bresp    <= 2'b00;
      s_axil_arready  <= 1'b0;
      s_axil_rvalid   <= 1'b0;
      s_axil_rresp    <= 2'b00;
      src_addr_reg    <= '0;
      dst_addr_reg    <= '0;
      frame_count_reg <= '0;
      irq_enable_reg  <= 1'b0;
      irq_status_reg  <= 1'b0;
      done_reg        <= 1'b0;
      start_rd_pulse  <= 1'b0;
      start_wr_pulse  <= 1'b0;
      start_both_pulse<= 1'b0;
      abort_pulse     <= 1'b0;
      soft_reset_pulse<= 1'b0;
    end else begin
      s_axil_awready   <= 1'b0;
      s_axil_wready    <= 1'b0;
      s_axil_arready   <= 1'b0;
      start_rd_pulse   <= 1'b0;
      start_wr_pulse   <= 1'b0;
      start_both_pulse <= 1'b0;
      abort_pulse      <= 1'b0;
      soft_reset_pulse <= 1'b0;

      if (s_axil_bvalid && s_axil_bready) s_axil_bvalid <= 1'b0;
      if (s_axil_rvalid && s_axil_rready) s_axil_rvalid <= 1'b0;

      if (!s_axil_bvalid && s_axil_awvalid && s_axil_wvalid) begin
        s_axil_awready <= 1'b1;
        s_axil_wready  <= 1'b1;
        s_axil_bvalid  <= 1'b1;
        s_axil_bresp   <= 2'b00;
        unique case (s_axil_awaddr[7:0])
          A_CONTROL[7:0]: begin
            start_rd_pulse    <= s_axil_wdata[0];
            start_wr_pulse    <= s_axil_wdata[1];
            start_both_pulse  <= s_axil_wdata[2];
            abort_pulse       <= s_axil_wdata[30];
            soft_reset_pulse  <= s_axil_wdata[31];
          end
          A_IRQ_ENABLE[7:0]: irq_enable_reg <= merge_wstrb({31'h0, irq_enable_reg}, s_axil_wdata, s_axil_wstrb)[0];
          A_IRQ_STATUS[7:0]: begin
            if (s_axil_wstrb[0] && s_axil_wdata[0]) irq_status_reg <= 1'b0;
          end
          A_SRC_ADDR_LO[7:0]: src_addr_reg[31:0]  <= merge_wstrb(src_addr_reg[31:0],  s_axil_wdata, s_axil_wstrb);
          A_SRC_ADDR_HI[7:0]: src_addr_reg[63:32] <= merge_wstrb(src_addr_reg[63:32], s_axil_wdata, s_axil_wstrb);
          A_DST_ADDR_LO[7:0]: dst_addr_reg[31:0]  <= merge_wstrb(dst_addr_reg[31:0],  s_axil_wdata, s_axil_wstrb);
          A_DST_ADDR_HI[7:0]: dst_addr_reg[63:32] <= merge_wstrb(dst_addr_reg[63:32], s_axil_wdata, s_axil_wstrb);
          A_FRAME_COUNT[7:0]: frame_count_reg     <= merge_wstrb(frame_count_reg, s_axil_wdata, s_axil_wstrb);
          default: ;
        endcase
      end

      if (!s_axil_rvalid && s_axil_arvalid) begin
        s_axil_arready <= 1'b1;
        s_axil_rvalid  <= 1'b1;
        s_axil_rresp   <= 2'b00;
      end

      if (soft_reset_pulse || abort_pulse) begin
        done_reg       <= 1'b0;
        irq_status_reg <= 1'b0;
      end else begin
        if (start_rd_pulse || start_wr_pulse || start_both_pulse) begin
          done_reg       <= 1'b0;
          irq_status_reg <= 1'b0;
        end else if (((rd_done_reg || !rd_start_req) && (wr_done_reg || !wr_start_req) && (rd_start_req || wr_start_req)) || error_reg) begin
          done_reg       <= 1'b1;
          irq_status_reg <= 1'b1;
        end
      end
    end
  end

  always_ff @(posedge aclk or negedge aresetn) begin
    if (!aresetn) begin
      rd_state          <= RD_IDLE;
      rd_addr           <= '0;
      rd_remain         <= '0;
      rd_burst_beats    <= '0;
      rd_beat_idx       <= '0;
      rd_frame_count    <= '0;
      rd_byte_count     <= '0;
      rd_done_reg       <= 1'b0;
      rd_start_req      <= 1'b0;
      rd_error_reg      <= 1'b0;
      rd_error_code_reg <= ERR_NONE;
      m_axi_rd_araddr   <= '0;
      m_axi_rd_arlen    <= '0;
      m_axi_rd_arvalid  <= 1'b0;
      pcm_rx_data       <= '0;
      pcm_rx_valid      <= 1'b0;
    end else begin
      if (pcm_rx_valid && pcm_rx_ready) pcm_rx_valid <= 1'b0;
      if (soft_reset_pulse || abort_pulse) begin
        rd_state         <= RD_IDLE;
        m_axi_rd_arvalid <= 1'b0;
        pcm_rx_valid     <= 1'b0;
        rd_done_reg      <= 1'b0;
        rd_start_req     <= 1'b0;
        rd_error_reg     <= 1'b0;
        rd_error_code_reg<= ERR_NONE;
      end else begin
        if (start_rd_pulse || start_both_pulse) begin
          rd_start_req <= 1'b1;
          rd_done_reg <= 1'b0;
          rd_error_reg <= 1'b0;
          rd_error_code_reg <= ERR_NONE;
        end

        unique case (rd_state)
          RD_IDLE: begin
            if (start_rd_pulse || start_both_pulse) begin
              if (src_addr_reg[2:0] != 3'b000 || frame_count_reg == 32'd0) begin
                rd_error_reg      <= 1'b1;
                rd_error_code_reg <= ERR_BAD_DESC;
                rd_done_reg    <= 1'b1;
                rd_start_req   <= 1'b1;
                rd_state       <= RD_DONE;
              end else begin
                rd_addr        <= src_addr_reg[AXI_ADDR_W-1:0];
                rd_remain      <= frame_count_reg;
                rd_frame_count <= '0;
                rd_byte_count  <= '0;
                rd_state       <= RD_AR;
              end
            end
          end

          RD_AR: begin
            rd_burst_beats   <= burst_len(rd_remain);
            rd_beat_idx      <= 8'd0;
            m_axi_rd_araddr  <= rd_addr;
            m_axi_rd_arlen   <= burst_len(rd_remain) - 8'd1;
            m_axi_rd_arvalid <= 1'b1;
            if (m_axi_rd_arvalid && m_axi_rd_arready) begin
              m_axi_rd_arvalid <= 1'b0;
              rd_state         <= RD_R;
            end
          end

          RD_R: begin
            if (m_axi_rd_rvalid && m_axi_rd_rready) begin
              pcm_rx_data    <= m_axi_rd_rdata;
              pcm_rx_valid   <= 1'b1;
              rd_frame_count <= rd_frame_count + 64'd1;
              rd_byte_count  <= rd_byte_count + 64'd8;
              if (m_axi_rd_rresp != 2'b00) begin
                rd_error_reg      <= 1'b1;
                rd_error_code_reg <= ERR_RD_RESP;
                rd_done_reg    <= 1'b1;
                rd_state       <= RD_DONE;
              end else if ((rd_beat_idx + 8'd1 == rd_burst_beats) != m_axi_rd_rlast) begin
                rd_error_reg      <= 1'b1;
                rd_error_code_reg <= ERR_RD_LAST;
                rd_done_reg    <= 1'b1;
                rd_state       <= RD_DONE;
              end else if (rd_beat_idx + 8'd1 == rd_burst_beats) begin
                rd_addr    <= rd_addr + ({24'h0, rd_burst_beats} << 3);
                rd_remain  <= rd_remain - {24'h0, rd_burst_beats};
                rd_state   <= (rd_remain == {24'h0, rd_burst_beats}) ? RD_DONE : RD_AR;
                rd_done_reg<= (rd_remain == {24'h0, rd_burst_beats});
              end else begin
                rd_beat_idx <= rd_beat_idx + 8'd1;
              end
            end
          end

          RD_DONE: begin
            rd_state <= RD_IDLE;
          end

          default: rd_state <= RD_IDLE;
        endcase
      end
    end
  end

  always_ff @(posedge aclk or negedge aresetn) begin
    if (!aresetn) begin
      wr_state          <= WR_IDLE;
      wr_addr           <= '0;
      wr_remain         <= '0;
      wr_burst_beats    <= '0;
      wr_beat_idx       <= '0;
      wr_frame_count    <= '0;
      wr_byte_count     <= '0;
      wr_done_reg       <= 1'b0;
      wr_start_req      <= 1'b0;
      wr_error_reg      <= 1'b0;
      wr_error_code_reg <= ERR_NONE;
      wr_data_pending   <= 1'b0;
      m_axi_wr_awaddr   <= '0;
      m_axi_wr_awlen    <= '0;
      m_axi_wr_awvalid  <= 1'b0;
      m_axi_wr_wdata    <= '0;
      m_axi_wr_wlast    <= 1'b0;
      m_axi_wr_wvalid   <= 1'b0;
      m_axi_wr_bready   <= 1'b0;
    end else begin
      if (soft_reset_pulse || abort_pulse) begin
        wr_state         <= WR_IDLE;
        m_axi_wr_awvalid <= 1'b0;
        m_axi_wr_wvalid  <= 1'b0;
        m_axi_wr_wlast   <= 1'b0;
        m_axi_wr_bready  <= 1'b0;
        wr_data_pending  <= 1'b0;
        wr_done_reg      <= 1'b0;
        wr_start_req     <= 1'b0;
        wr_error_reg     <= 1'b0;
        wr_error_code_reg<= ERR_NONE;
      end else begin
        if (start_wr_pulse || start_both_pulse) begin
          wr_start_req <= 1'b1;
          wr_done_reg <= 1'b0;
          wr_error_reg <= 1'b0;
          wr_error_code_reg <= ERR_NONE;
        end

        unique case (wr_state)
          WR_IDLE: begin
            if (start_wr_pulse || start_both_pulse) begin
              if (dst_addr_reg[2:0] != 3'b000 || frame_count_reg == 32'd0) begin
                wr_error_reg      <= 1'b1;
                wr_error_code_reg <= ERR_BAD_DESC;
                wr_done_reg    <= 1'b1;
                wr_start_req   <= 1'b1;
                wr_state       <= WR_DONE;
              end else begin
                wr_addr        <= dst_addr_reg[AXI_ADDR_W-1:0];
                wr_remain      <= frame_count_reg;
                wr_frame_count <= '0;
                wr_byte_count  <= '0;
                wr_state       <= WR_AW;
              end
            end
          end

          WR_AW: begin
            wr_burst_beats   <= burst_len(wr_remain);
            wr_beat_idx      <= 8'd0;
            m_axi_wr_awaddr  <= wr_addr;
            m_axi_wr_awlen   <= burst_len(wr_remain) - 8'd1;
            m_axi_wr_awvalid <= 1'b1;
            if (m_axi_wr_awvalid && m_axi_wr_awready) begin
              m_axi_wr_awvalid <= 1'b0;
              wr_state         <= WR_W;
            end
          end

          WR_W: begin
            if (!wr_data_pending && pcm_tx_valid && pcm_tx_ready) begin
              m_axi_wr_wdata  <= pcm_tx_data;
              m_axi_wr_wlast  <= (wr_beat_idx + 8'd1 == wr_burst_beats);
              m_axi_wr_wvalid <= 1'b1;
              wr_data_pending <= 1'b1;
            end
            if (m_axi_wr_wvalid && m_axi_wr_wready) begin
              m_axi_wr_wvalid <= 1'b0;
              wr_data_pending <= 1'b0;
              wr_frame_count  <= wr_frame_count + 64'd1;
              wr_byte_count   <= wr_byte_count + 64'd8;
              if (wr_beat_idx + 8'd1 == wr_burst_beats) begin
                m_axi_wr_wlast  <= 1'b0;
                m_axi_wr_bready <= 1'b1;
                wr_state        <= WR_B;
              end else begin
                wr_beat_idx <= wr_beat_idx + 8'd1;
              end
            end
          end

          WR_B: begin
            if (m_axi_wr_bvalid && m_axi_wr_bready) begin
              m_axi_wr_bready <= 1'b0;
              if (m_axi_wr_bresp != 2'b00) begin
                wr_error_reg      <= 1'b1;
                wr_error_code_reg <= ERR_WR_RESP;
                wr_done_reg    <= 1'b1;
                wr_state       <= WR_DONE;
              end else begin
                wr_addr   <= wr_addr + ({24'h0, wr_burst_beats} << 3);
                wr_remain <= wr_remain - {24'h0, wr_burst_beats};
                if (wr_remain == {24'h0, wr_burst_beats}) begin
                  wr_done_reg <= 1'b1;
                  wr_state    <= WR_DONE;
                end else begin
                  wr_state <= WR_AW;
                end
              end
            end
          end

          WR_DONE: begin
            wr_state <= WR_IDLE;
          end

          default: wr_state <= WR_IDLE;
        endcase
      end
    end
  end

endmodule
