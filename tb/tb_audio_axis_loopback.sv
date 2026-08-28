`timescale 1ns/1ps

module tb_audio_axis_loopback;
  localparam int FRAME_COUNT = 257;

  logic clk = 1'b0;
  logic resetn = 1'b0;
  logic [63:0] s_data;
  logic [7:0]  s_keep;
  logic s_last;
  logic s_valid;
  logic s_ready;
  logic [63:0] m_data;
  logic [7:0]  m_keep;
  logic m_last;
  logic m_valid;
  logic m_ready;

  logic [63:0] expected_data [0:FRAME_COUNT-1];
  logic [7:0]  expected_keep [0:FRAME_COUNT-1];
  logic        expected_last [0:FRAME_COUNT-1];
  int sent;
  int received;
  int errors;
  int cycles;

  always #5 clk = ~clk;

  audio_axis_loopback dut (
    .aclk(clk), .aresetn(resetn),
    .s_axis_tdata(s_data), .s_axis_tkeep(s_keep),
    .s_axis_tlast(s_last), .s_axis_tvalid(s_valid),
    .s_axis_tready(s_ready),
    .m_axis_tdata(m_data), .m_axis_tkeep(m_keep),
    .m_axis_tlast(m_last), .m_axis_tvalid(m_valid),
    .m_axis_tready(m_ready)
  );

  function automatic logic [63:0] frame(input int n);
    logic [23:0] left;
    logic [23:0] right;
    begin
      left  = 24'h800000 + n;
      right = 24'h7fffff - (n * 3);
      frame = {8'h5a, right, 8'ha5, left};
    end
  endfunction

  always_ff @(posedge clk) begin
    if (!resetn) begin
      sent     <= 0;
      received <= 0;
      errors   <= 0;
      cycles   <= 0;
      s_valid  <= 1'b0;
      s_data   <= '0;
      s_keep   <= '0;
      s_last   <= 1'b0;
      m_ready  <= 1'b0;
    end else begin
      cycles  <= cycles + 1;
      m_ready <= (($urandom % 4) != 0);

      if (s_valid && s_ready) begin
        expected_data[sent] <= s_data;
        expected_keep[sent] <= s_keep;
        expected_last[sent] <= s_last;
        sent <= sent + 1;
        s_valid <= 1'b0;
      end

      // Insert source bubbles deliberately.  Waiting until VALID is low also
      // keeps the generator index unambiguous when a transfer is accepted.
      if (!s_valid && (sent < FRAME_COUNT) && (($urandom % 3) != 0)) begin
        s_data  <= frame(sent);
        s_keep  <= (sent == FRAME_COUNT-1) ? 8'h0f : 8'hff;
        s_last  <= (sent == FRAME_COUNT-1);
        s_valid <= 1'b1;
      end

      if (m_valid && m_ready) begin
        if (m_data !== expected_data[received]) begin
          $error("frame %0d data mismatch: got %016x expected %016x",
                 received, m_data, expected_data[received]);
          errors <= errors + 1;
        end
        if (m_keep !== expected_keep[received]) begin
          $error("frame %0d keep mismatch", received);
          errors <= errors + 1;
        end
        if (m_last !== expected_last[received]) begin
          $error("frame %0d last mismatch", received);
          errors <= errors + 1;
        end
        received <= received + 1;
      end

      if ((received == FRAME_COUNT) && !m_valid) begin
        if (errors == 0) begin
          $display("PASS: %0d 64-bit frames looped back bit-exactly with backpressure", FRAME_COUNT);
          $finish;
        end else begin
          $fatal(1, "FAIL: %0d errors", errors);
        end
      end

      if (cycles > 10000) $fatal(1, "FAIL: timeout sent=%0d received=%0d", sent, received);
    end
  end

  initial begin
    repeat (5) @(posedge clk);
    resetn = 1'b1;
  end

endmodule
