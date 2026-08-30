`timescale 1ns/1ps

module tb_anc_pcm_dma_axi64;
  localparam int AXI_ADDR_W = 32;
  localparam int AXI_ID_W   = 4;
  localparam int BURST_MAX  = 16;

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
  localparam logic [31:0] A_WR_FRAMES_LO  = 32'h030;
  localparam logic [31:0] A_RD_BYTES_LO   = 32'h038;
  localparam logic [31:0] A_WR_BYTES_LO   = 32'h040;
  localparam logic [31:0] A_ERROR_CODE    = 32'h048;

  localparam logic [31:0] ST_RD_BUSY = 32'h0000_0001;
  localparam logic [31:0] ST_WR_BUSY = 32'h0000_0002;
  localparam logic [31:0] ST_DONE    = 32'h0000_0004;
  localparam logic [31:0] ST_ERROR   = 32'h0000_0008;
  localparam logic [31:0] ST_IRQ     = 32'h0000_0010;

  logic aclk;
  logic aresetn;

  logic [31:0] s_axil_awaddr;
  logic        s_axil_awvalid;
  logic        s_axil_awready;
  logic [31:0] s_axil_wdata;
  logic [3:0]  s_axil_wstrb;
  logic        s_axil_wvalid;
  logic        s_axil_wready;
  logic [1:0]  s_axil_bresp;
  logic        s_axil_bvalid;
  logic        s_axil_bready;
  logic [31:0] s_axil_araddr;
  logic        s_axil_arvalid;
  logic        s_axil_arready;
  logic [31:0] s_axil_rdata;
  logic [1:0]  s_axil_rresp;
  logic        s_axil_rvalid;
  logic        s_axil_rready;

  logic [AXI_ID_W-1:0]   m_axi_rd_arid;
  logic [AXI_ADDR_W-1:0] m_axi_rd_araddr;
  logic [7:0]            m_axi_rd_arlen;
  logic [2:0]            m_axi_rd_arsize;
  logic [1:0]            m_axi_rd_arburst;
  logic                  m_axi_rd_arvalid;
  logic                  m_axi_rd_arready;
  logic [AXI_ID_W-1:0]   m_axi_rd_rid;
  logic [63:0]           m_axi_rd_rdata;
  logic [1:0]            m_axi_rd_rresp;
  logic                  m_axi_rd_rlast;
  logic                  m_axi_rd_rvalid;
  logic                  m_axi_rd_rready;

  logic [AXI_ID_W-1:0]   m_axi_wr_awid;
  logic [AXI_ADDR_W-1:0] m_axi_wr_awaddr;
  logic [7:0]            m_axi_wr_awlen;
  logic [2:0]            m_axi_wr_awsize;
  logic [1:0]            m_axi_wr_awburst;
  logic                  m_axi_wr_awvalid;
  logic                  m_axi_wr_awready;
  logic [63:0]           m_axi_wr_wdata;
  logic [7:0]            m_axi_wr_wstrb;
  logic                  m_axi_wr_wlast;
  logic                  m_axi_wr_wvalid;
  logic                  m_axi_wr_wready;
  logic [AXI_ID_W-1:0]   m_axi_wr_bid;
  logic [1:0]            m_axi_wr_bresp;
  logic                  m_axi_wr_bvalid;
  logic                  m_axi_wr_bready;

  logic [63:0] pcm_rx_data;
  logic [31:0] pcm_rx_left;
  logic [31:0] pcm_rx_right;
  logic [23:0] pcm_rx_left_24;
  logic [23:0] pcm_rx_right_24;
  logic        pcm_rx_valid;
  logic        pcm_rx_ready;
  logic [63:0] pcm_tx_data;
  logic        pcm_tx_valid;
  logic        pcm_tx_ready;
  logic        irq;

  logic [63:0] rd_mem [0:4095];
  logic [63:0] wr_mem [0:4095];
  logic [63:0] tx_vec [0:255];
  logic [63:0] rx_vec [0:255];

  integer errors;
  integer case_count;
  integer rx_expected;
  integer rx_seen;
  integer tx_idx;
  integer tx_total;
  integer rd_cmd_count;
  integer rd_beat_count;
  integer wr_cmd_count;
  integer wr_beat_count;
  integer rd_proto_errors;
  integer wr_proto_errors;
  integer rd_base_idx;
  integer wr_base_idx;

  integer r_active;
  integer r_beats_left;
  integer r_beat_index;
  integer r_base_word;

  integer w_active;
  integer w_beats_left;
  integer w_beat_index;
  integer w_base_word;

  anc_pcm_dma_axi64 #(
    .AXI_ADDR_W(AXI_ADDR_W),
    .AXI_ID_W(AXI_ID_W),
    .BURST_MAX(BURST_MAX)
  ) dut (
    .aclk(aclk),
    .aresetn(aresetn),
    .s_axil_awaddr(s_axil_awaddr),
    .s_axil_awvalid(s_axil_awvalid),
    .s_axil_awready(s_axil_awready),
    .s_axil_wdata(s_axil_wdata),
    .s_axil_wstrb(s_axil_wstrb),
    .s_axil_wvalid(s_axil_wvalid),
    .s_axil_wready(s_axil_wready),
    .s_axil_bresp(s_axil_bresp),
    .s_axil_bvalid(s_axil_bvalid),
    .s_axil_bready(s_axil_bready),
    .s_axil_araddr(s_axil_araddr),
    .s_axil_arvalid(s_axil_arvalid),
    .s_axil_arready(s_axil_arready),
    .s_axil_rdata(s_axil_rdata),
    .s_axil_rresp(s_axil_rresp),
    .s_axil_rvalid(s_axil_rvalid),
    .s_axil_rready(s_axil_rready),
    .m_axi_rd_arid(m_axi_rd_arid),
    .m_axi_rd_araddr(m_axi_rd_araddr),
    .m_axi_rd_arlen(m_axi_rd_arlen),
    .m_axi_rd_arsize(m_axi_rd_arsize),
    .m_axi_rd_arburst(m_axi_rd_arburst),
    .m_axi_rd_arvalid(m_axi_rd_arvalid),
    .m_axi_rd_arready(m_axi_rd_arready),
    .m_axi_rd_rid(m_axi_rd_rid),
    .m_axi_rd_rdata(m_axi_rd_rdata),
    .m_axi_rd_rresp(m_axi_rd_rresp),
    .m_axi_rd_rlast(m_axi_rd_rlast),
    .m_axi_rd_rvalid(m_axi_rd_rvalid),
    .m_axi_rd_rready(m_axi_rd_rready),
    .m_axi_wr_awid(m_axi_wr_awid),
    .m_axi_wr_awaddr(m_axi_wr_awaddr),
    .m_axi_wr_awlen(m_axi_wr_awlen),
    .m_axi_wr_awsize(m_axi_wr_awsize),
    .m_axi_wr_awburst(m_axi_wr_awburst),
    .m_axi_wr_awvalid(m_axi_wr_awvalid),
    .m_axi_wr_awready(m_axi_wr_awready),
    .m_axi_wr_wdata(m_axi_wr_wdata),
    .m_axi_wr_wstrb(m_axi_wr_wstrb),
    .m_axi_wr_wlast(m_axi_wr_wlast),
    .m_axi_wr_wvalid(m_axi_wr_wvalid),
    .m_axi_wr_wready(m_axi_wr_wready),
    .m_axi_wr_bid(m_axi_wr_bid),
    .m_axi_wr_bresp(m_axi_wr_bresp),
    .m_axi_wr_bvalid(m_axi_wr_bvalid),
    .m_axi_wr_bready(m_axi_wr_bready),
    .pcm_rx_data(pcm_rx_data),
    .pcm_rx_left(pcm_rx_left),
    .pcm_rx_right(pcm_rx_right),
    .pcm_rx_left_24(pcm_rx_left_24),
    .pcm_rx_right_24(pcm_rx_right_24),
    .pcm_rx_valid(pcm_rx_valid),
    .pcm_rx_ready(pcm_rx_ready),
    .pcm_tx_data(pcm_tx_data),
    .pcm_tx_valid(pcm_tx_valid),
    .pcm_tx_ready(pcm_tx_ready),
    .irq(irq)
  );

  initial begin
    aclk = 1'b0;
    forever #10 aclk = ~aclk;
  end

  assign pcm_tx_valid = (tx_idx < tx_total);
  assign pcm_tx_data  = tx_vec[tx_idx];

  task fail(input string msg);
    begin
      errors = errors + 1;
      $display("FAIL: %s", msg);
    end
  endtask

  task check32(input string name, input logic [31:0] got, input logic [31:0] exp);
    begin
      if (got !== exp) begin
        errors = errors + 1;
        $display("FAIL: %s got=0x%08x exp=0x%08x", name, got, exp);
      end
    end
  endtask

  task check64(input string name, input logic [63:0] got, input logic [63:0] exp);
    begin
      if (got !== exp) begin
        errors = errors + 1;
        $display("FAIL: %s got=0x%016x exp=0x%016x", name, got, exp);
      end
    end
  endtask

  function automatic logic [63:0] pcm_word(input int i);
    logic [31:0] l;
    logic [31:0] r;
    begin
      l = {8'hA5, (24'h001000 + i[23:0])};
      r = {8'h5A, (24'h100000 + (i * 3))};
      pcm_word = {r, l};
    end
  endfunction

  task reset_counters;
    begin
      rd_cmd_count = 0;
      rd_beat_count = 0;
      wr_cmd_count = 0;
      wr_beat_count = 0;
      rd_proto_errors = 0;
      wr_proto_errors = 0;
      rx_seen = 0;
      tx_idx = 0;
      tx_total = 0;
    end
  endtask

  task axil_write(input logic [31:0] addr, input logic [31:0] data);
    begin
      @(posedge aclk);
      s_axil_awaddr  <= addr;
      s_axil_wdata   <= data;
      s_axil_wstrb   <= 4'hf;
      s_axil_awvalid <= 1'b1;
      s_axil_wvalid  <= 1'b1;
      s_axil_bready  <= 1'b1;
      wait (s_axil_bvalid === 1'b1);
      if (s_axil_bresp !== 2'b00) fail("AXI-Lite write response error");
      @(posedge aclk);
      s_axil_awvalid <= 1'b0;
      s_axil_wvalid  <= 1'b0;
      s_axil_bready  <= 1'b0;
      s_axil_awaddr  <= 32'h0;
      s_axil_wdata   <= 32'h0;
    end
  endtask

  task axil_read(input logic [31:0] addr, output logic [31:0] data);
    begin
      @(posedge aclk);
      s_axil_araddr  <= addr;
      s_axil_arvalid <= 1'b1;
      s_axil_rready  <= 1'b1;
      wait (s_axil_rvalid === 1'b1);
      data = s_axil_rdata;
      if (s_axil_rresp !== 2'b00) fail("AXI-Lite read response error");
      @(posedge aclk);
      s_axil_arvalid <= 1'b0;
      s_axil_rready  <= 1'b0;
      s_axil_araddr  <= 32'h0;
    end
  endtask

  task wait_done(output logic [31:0] status);
    int timeout;
    begin
      status = 32'h0;
      timeout = 0;
      while (((status & (ST_DONE | ST_ERROR)) == 0) && timeout < 20000) begin
        axil_read(A_STATUS, status);
        timeout++;
      end
      if (timeout >= 20000) fail("DMA timeout");
    end
  endtask

  task program_desc(input logic [31:0] src, input logic [31:0] dst, input int frames);
    begin
      axil_write(A_SRC_ADDR_LO, src);
      axil_write(A_SRC_ADDR_HI, 32'h0);
      axil_write(A_DST_ADDR_LO, dst);
      axil_write(A_DST_ADDR_HI, 32'h0);
      axil_write(A_FRAME_COUNT, frames[31:0]);
    end
  endtask

  task clear_irq;
    begin
      axil_write(A_IRQ_STATUS, 32'h1);
      repeat (2) @(posedge aclk);
    end
  endtask

  task run_read_case;
    logic [31:0] status;
    logic [31:0] count;
    int i;
    begin
      case_count++;
      $display("CASE %0d: read DMA with PCM backpressure", case_count);
      reset_counters();
      rd_base_idx = 32'h1000 >> 3;
      rx_expected = 20;
      for (i = 0; i < rx_expected; i++) begin
        rd_mem[rd_base_idx + i] = pcm_word(i);
        rx_vec[i] = pcm_word(i);
      end
      program_desc(32'h1000, 32'h8000, rx_expected);
      axil_write(A_IRQ_ENABLE, 32'h1);
      axil_write(A_CONTROL, 32'h1);
      wait_done(status);
      if ((status & ST_ERROR) != 0) fail("unexpected read error");
      if ((status & ST_DONE) == 0) fail("read done not set");
      if ((status & ST_IRQ) == 0 || irq !== 1'b1) fail("read irq not asserted");
      check32("read frames", rx_seen[31:0], rx_expected[31:0]);
      axil_read(A_RD_FRAMES_LO, count);
      check32("read frame counter", count, rx_expected[31:0]);
      axil_read(A_RD_BYTES_LO, count);
      check32("read byte counter", count, (rx_expected * 8));
      check32("read command count", rd_cmd_count[31:0], 32'd2);
      check32("read beat count", rd_beat_count[31:0], rx_expected[31:0]);
      check32("read protocol errors", rd_proto_errors[31:0], 32'd0);
      clear_irq();
    end
  endtask

  task run_write_case;
    logic [31:0] status;
    logic [31:0] count;
    int i;
    begin
      case_count++;
      $display("CASE %0d: write DMA from PCM stream", case_count);
      reset_counters();
      wr_base_idx = 32'h2000 >> 3;
      tx_total = 19;
      for (i = 0; i < tx_total; i++) begin
        tx_vec[i] = pcm_word(100 + i);
        wr_mem[wr_base_idx + i] = 64'h0;
      end
      program_desc(32'h1000, 32'h2000, tx_total);
      axil_write(A_CONTROL, 32'h2);
      wait_done(status);
      if ((status & ST_ERROR) != 0) fail("unexpected write error");
      if ((status & ST_DONE) == 0) fail("write done not set");
      for (i = 0; i < tx_total; i++) check64("write memory", wr_mem[wr_base_idx + i], tx_vec[i]);
      axil_read(A_WR_FRAMES_LO, count);
      check32("write frame counter", count, tx_total[31:0]);
      axil_read(A_WR_BYTES_LO, count);
      check32("write byte counter", count, (tx_total * 8));
      check32("write command count", wr_cmd_count[31:0], 32'd2);
      check32("write beat count", wr_beat_count[31:0], tx_total[31:0]);
      check32("write protocol errors", wr_proto_errors[31:0], 32'd0);
      clear_irq();
    end
  endtask

  task run_bidir_case;
    logic [31:0] status;
    int i;
    begin
      case_count++;
      $display("CASE %0d: simultaneous read/write DMA", case_count);
      reset_counters();
      rd_base_idx = 32'h3000 >> 3;
      wr_base_idx = 32'h4000 >> 3;
      rx_expected = 7;
      tx_total = 7;
      for (i = 0; i < 7; i++) begin
        rd_mem[rd_base_idx + i] = pcm_word(200 + i);
        rx_vec[i] = pcm_word(200 + i);
        tx_vec[i] = pcm_word(300 + i);
        wr_mem[wr_base_idx + i] = 64'h0;
      end
      program_desc(32'h3000, 32'h4000, 7);
      axil_write(A_CONTROL, 32'h4);
      wait_done(status);
      if ((status & ST_ERROR) != 0) fail("unexpected bidirectional error");
      check32("bidir rx frames", rx_seen[31:0], 32'd7);
      for (i = 0; i < 7; i++) check64("bidir write memory", wr_mem[wr_base_idx + i], tx_vec[i]);
      clear_irq();
    end
  endtask

  task run_bad_desc_case;
    logic [31:0] status;
    logic [31:0] err;
    begin
      case_count++;
      $display("CASE %0d: bad descriptor error", case_count);
      reset_counters();
      program_desc(32'h1004, 32'h2000, 4);
      axil_write(A_CONTROL, 32'h1);
      wait_done(status);
      if ((status & ST_ERROR) == 0) fail("bad descriptor did not set error");
      axil_read(A_ERROR_CODE, err);
      check32("bad descriptor error code", err, 32'h1);
      clear_irq();
      axil_write(A_CONTROL, 32'h8000_0000);
      repeat (4) @(posedge aclk);
    end
  endtask

  always_ff @(posedge aclk or negedge aresetn) begin
    if (!aresetn) begin
      m_axi_rd_arready <= 1'b0;
      m_axi_rd_rvalid  <= 1'b0;
      m_axi_rd_rlast   <= 1'b0;
      m_axi_rd_rresp   <= 2'b00;
      m_axi_rd_rid     <= '0;
      m_axi_rd_rdata   <= '0;
      r_active         <= 0;
      r_beats_left     <= 0;
      r_beat_index     <= 0;
      r_base_word      <= 0;
    end else begin
      m_axi_rd_arready <= 1'b0;
      if (!r_active && !m_axi_rd_rvalid && m_axi_rd_arvalid) begin
        m_axi_rd_arready <= 1'b1;
        r_active         <= 1;
        r_beats_left     <= m_axi_rd_arlen + 1;
        r_beat_index     <= 0;
        r_base_word      <= m_axi_rd_araddr[31:3];
        rd_cmd_count     <= rd_cmd_count + 1;
        if (m_axi_rd_arsize !== 3'd3 || m_axi_rd_arburst !== 2'b01 || m_axi_rd_arlen >= BURST_MAX[7:0]) rd_proto_errors <= rd_proto_errors + 1;
      end

      if (r_active && !m_axi_rd_rvalid) begin
        m_axi_rd_rvalid <= 1'b1;
        m_axi_rd_rresp  <= 2'b00;
        m_axi_rd_rid    <= m_axi_rd_arid;
        m_axi_rd_rdata  <= rd_mem[r_base_word + r_beat_index];
        m_axi_rd_rlast  <= (r_beats_left == 1);
      end else if (r_active && m_axi_rd_rvalid && m_axi_rd_rready) begin
        rd_beat_count <= rd_beat_count + 1;
        if (r_beats_left == 1) begin
          r_active        <= 0;
          m_axi_rd_rvalid <= 1'b0;
          m_axi_rd_rlast  <= 1'b0;
        end else begin
          r_beats_left    <= r_beats_left - 1;
          r_beat_index    <= r_beat_index + 1;
          m_axi_rd_rdata  <= rd_mem[r_base_word + r_beat_index + 1];
          m_axi_rd_rlast  <= (r_beats_left == 2);
        end
      end
    end
  end

  always_ff @(posedge aclk or negedge aresetn) begin
    if (!aresetn) begin
      m_axi_wr_awready <= 1'b0;
      m_axi_wr_wready  <= 1'b0;
      m_axi_wr_bvalid  <= 1'b0;
      m_axi_wr_bresp   <= 2'b00;
      m_axi_wr_bid     <= '0;
      w_active         <= 0;
      w_beats_left     <= 0;
      w_beat_index     <= 0;
      w_base_word      <= 0;
    end else begin
      m_axi_wr_awready <= 1'b0;
      if (!w_active && !m_axi_wr_bvalid && m_axi_wr_awvalid) begin
        m_axi_wr_awready <= 1'b1;
        m_axi_wr_wready  <= 1'b1;
        w_active         <= 1;
        w_beats_left     <= m_axi_wr_awlen + 1;
        w_beat_index     <= 0;
        w_base_word      <= m_axi_wr_awaddr[31:3];
        wr_cmd_count     <= wr_cmd_count + 1;
        if (m_axi_wr_awsize !== 3'd3 || m_axi_wr_awburst !== 2'b01 || m_axi_wr_awlen >= BURST_MAX[7:0]) wr_proto_errors <= wr_proto_errors + 1;
      end

      if (w_active && m_axi_wr_wvalid && m_axi_wr_wready) begin
        wr_beat_count <= wr_beat_count + 1;
        if (m_axi_wr_wstrb !== 8'hff) wr_proto_errors <= wr_proto_errors + 1;
        if ((w_beats_left == 1 && !m_axi_wr_wlast) || (w_beats_left != 1 && m_axi_wr_wlast)) wr_proto_errors <= wr_proto_errors + 1;
        wr_mem[w_base_word + w_beat_index] <= m_axi_wr_wdata;
        w_beats_left <= w_beats_left - 1;
        w_beat_index <= w_beat_index + 1;
        if (w_beats_left == 1) begin
          w_active        <= 0;
          m_axi_wr_wready <= 1'b0;
          m_axi_wr_bvalid <= 1'b1;
          m_axi_wr_bresp  <= 2'b00;
          m_axi_wr_bid    <= m_axi_wr_awid;
        end
      end

      if (m_axi_wr_bvalid && m_axi_wr_bready) m_axi_wr_bvalid <= 1'b0;
    end
  end

  always_ff @(posedge aclk or negedge aresetn) begin
    if (!aresetn) begin
      tx_idx <= 0;
    end else if (pcm_tx_valid && pcm_tx_ready) begin
      tx_idx <= tx_idx + 1;
    end
  end

  always_ff @(posedge aclk or negedge aresetn) begin
    if (!aresetn) begin
      pcm_rx_ready <= 1'b0;
    end else begin
      pcm_rx_ready <= (($time / 20) % 5) != 2;
      if (pcm_rx_valid && pcm_rx_ready) begin
        if (rx_seen >= rx_expected) begin
          fail("unexpected RX PCM frame");
        end else begin
          check64("RX PCM frame", pcm_rx_data, rx_vec[rx_seen]);
          check32("RX left channel", pcm_rx_left, rx_vec[rx_seen][31:0]);
          check32("RX right channel", pcm_rx_right, rx_vec[rx_seen][63:32]);
          check32("RX left 24", {8'h0, pcm_rx_left_24}, {8'h0, rx_vec[rx_seen][23:0]});
          check32("RX right 24", {8'h0, pcm_rx_right_24}, {8'h0, rx_vec[rx_seen][55:32]});
        end
        rx_seen <= rx_seen + 1;
      end
    end
  end

  initial begin
    errors = 0;
    case_count = 0;
    reset_counters();
    s_axil_awaddr = 32'h0;
    s_axil_awvalid = 1'b0;
    s_axil_wdata = 32'h0;
    s_axil_wstrb = 4'h0;
    s_axil_wvalid = 1'b0;
    s_axil_bready = 1'b0;
    s_axil_araddr = 32'h0;
    s_axil_arvalid = 1'b0;
    s_axil_rready = 1'b0;

    aresetn = 1'b0;
    repeat (8) @(posedge aclk);
    aresetn = 1'b1;
    repeat (4) @(posedge aclk);

    run_read_case();
    run_write_case();
    run_bidir_case();
    run_bad_desc_case();

    if (errors == 0) begin
      $display("PASS: %0d ANC PCM DMA self-check cases passed", case_count);
      $finish;
    end else begin
      $display("FAIL: %0d errors across %0d cases", errors, case_count);
      $finish;
    end
  end
endmodule
