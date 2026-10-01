`timescale 1ns/1ps
// Phase 5: small asynchronous FIFO carrying complete atomic audio frames
// across the audio_clk <-> pl_clk boundary (see
// docs/phase5_i2s_codec_plan.md, "Clocking, and the real-time budget" --
// pl_clk is not an integer multiple of the audio clocks, so this crossing
// is unavoidable, unlike everywhere else in this project). Standard
// dual-clock FIFO: a small dual-port memory, Gray-coded read/write
// pointers, and a 2-flop synchronizer for each pointer crossing into the
// other domain -- deliberately hand-written rather than an IP-generated
// macro (e.g. Xilinx XPM) so it stays independently simulatable in
// Xcelium without relying on Xilinx simulation libraries, matching how the
// rest of this project's RTL has been developed and verified.
//
// `wr_rst_n`/`rd_rst_n` must each already be synchronized to their own
// clock domain by the caller (e.g. two independent reset synchronizers off
// one system reset) -- this module does not do that itself, the same way
// anc_fxlms_24k_bram assumes its own rst_n is already clean.
module audio_cdc_fifo #(
  parameter int WIDTH = 48,
  // Four entries suffice for the fixed clock ratios of the core audio path.
  parameter int DEPTH_LOG2 = 2,
  // Large FIFOs need an unreset memory read register for block-RAM inference.
  // With 0, rd_data is unspecified until rd_valid; pointer/valid reset stays
  // unchanged. Default preserves the legacy reset value for other consumers.
  parameter bit RESET_READ_DATA = 1
) (
  input  logic wr_clk,
  input  logic wr_rst_n,
  input  logic [WIDTH-1:0] wr_data,
  input  logic wr_en,
  output logic wr_full,
  // Combinational, single-cycle "an overflowing write was attempted this
  // cycle" pulse -- the write itself is still safely dropped by the
  // wr_en && !wr_full gating below regardless of whether a caller latches
  // this pulse into a sticky status bit.
  output logic wr_overflow,

  input  logic rd_clk,
  input  logic rd_rst_n,
  output logic [WIDTH-1:0] rd_data,
  output logic rd_valid,
  input  logic rd_en,
  output logic rd_empty,
  // Same idea as wr_overflow, for an attempted pop while empty.
  output logic rd_underflow
);
  localparam int DEPTH = 1 << DEPTH_LOG2;
  initial if(DEPTH_LOG2<2) $fatal(1,"audio_cdc_fifo requires DEPTH_LOG2>=2");

  logic [WIDTH-1:0] mem [0:DEPTH-1];

  // Binary pointers (one extra bit beyond the address width, standard
  // async-FIFO trick so wrapped-vs-unwrapped equality distinguishes full
  // from empty) and their Gray-coded counterparts, which are the only
  // thing actually crossing domains -- Gray coding guarantees at most one
  // bit changes per increment, so a 2-flop synchronizer on the far side
  // can never observe a torn, meaningless intermediate value.
  logic [DEPTH_LOG2:0] wr_ptr_bin, wr_ptr_gray;
  logic [DEPTH_LOG2:0] rd_ptr_bin, rd_ptr_gray;
  logic [DEPTH_LOG2:0] wr_ptr_gray_rd_sync1, wr_ptr_gray_rd_sync2;
  logic [DEPTH_LOG2:0] rd_ptr_gray_wr_sync1, rd_ptr_gray_wr_sync2;

  function automatic logic [DEPTH_LOG2:0] bin2gray(input logic [DEPTH_LOG2:0] b);
    bin2gray = b ^ (b >> 1);
  endfunction

  // Keep RAM access in purely clocked processes. Asynchronous reset on the
  // read data prevents Vivado from inferring a dual-clock block RAM.
  always_ff @(posedge wr_clk) begin
    if (wr_rst_n && wr_en && !wr_full)
      mem[wr_ptr_bin[DEPTH_LOG2-1:0]] <= wr_data;
  end
  generate
    if (RESET_READ_DATA) begin : g_reset_read
      always_ff @(posedge rd_clk or negedge rd_rst_n) begin
        if (!rd_rst_n) rd_data <= '0;
        else if (rd_en && !rd_empty)
          rd_data <= mem[rd_ptr_bin[DEPTH_LOG2-1:0]];
      end
    end else begin : g_ram_read
      always_ff @(posedge rd_clk) begin
        if (rd_rst_n && rd_en && !rd_empty)
          rd_data <= mem[rd_ptr_bin[DEPTH_LOG2-1:0]];
      end
    end
  endgenerate

  // -------- write domain --------
  always_ff @(posedge wr_clk or negedge wr_rst_n) begin
    if (!wr_rst_n) begin
      wr_ptr_bin <= '0;
      wr_ptr_gray <= '0;
    end else if (wr_en && !wr_full) begin
      wr_ptr_bin  <= wr_ptr_bin + 1'b1;
      wr_ptr_gray <= bin2gray(wr_ptr_bin + 1'b1);
    end
  end

  always_ff @(posedge wr_clk or negedge wr_rst_n) begin
    if (!wr_rst_n) begin
      rd_ptr_gray_wr_sync1 <= '0;
      rd_ptr_gray_wr_sync2 <= '0;
    end else begin
      rd_ptr_gray_wr_sync1 <= rd_ptr_gray;
      rd_ptr_gray_wr_sync2 <= rd_ptr_gray_wr_sync1;
    end
  end

  // Full when the current write pointer, Gray-coded, equals the synchronized
  // read pointer with its top two bits inverted -- the standard Gray-code
  // full test (distinguishes "caught up a full lap" from "empty").
  assign wr_full = (wr_ptr_gray ==
                     {~rd_ptr_gray_wr_sync2[DEPTH_LOG2:DEPTH_LOG2-1],
                      rd_ptr_gray_wr_sync2[DEPTH_LOG2-2:0]});
  assign wr_overflow = wr_en && wr_full;

  // -------- read domain --------
  // Synchronous (registered) read: rd_data reflects the entry popped by
  // rd_en one cycle after rd_en fires, not the same cycle -- the same
  // one-cycle BRAM-read latency convention this project's core already
  // uses for u_hist/shat/w_ctrl (address registered one cycle before the
  // data is valid). rd_valid pulses exactly that one cycle, generated in
  // the pointer process from the same condition as rd_data itself, so a
  // consumer never has to externally reconstruct "is rd_data fresh yet" --
  // it just waits for rd_valid.
  always_ff @(posedge rd_clk or negedge rd_rst_n) begin
    if (!rd_rst_n) begin
      rd_ptr_bin <= '0;
      rd_ptr_gray <= '0;
      rd_valid <= 1'b0;
    end else begin
      rd_valid <= 1'b0;
      if (rd_en && !rd_empty) begin
        rd_ptr_bin  <= rd_ptr_bin + 1'b1;
        rd_ptr_gray <= bin2gray(rd_ptr_bin + 1'b1);
        rd_valid <= 1'b1;
      end
    end
  end

  always_ff @(posedge rd_clk or negedge rd_rst_n) begin
    if (!rd_rst_n) begin
      wr_ptr_gray_rd_sync1 <= '0;
      wr_ptr_gray_rd_sync2 <= '0;
    end else begin
      wr_ptr_gray_rd_sync1 <= wr_ptr_gray;
      wr_ptr_gray_rd_sync2 <= wr_ptr_gray_rd_sync1;
    end
  end

  assign rd_empty = (rd_ptr_gray == wr_ptr_gray_rd_sync2);
  assign rd_underflow = rd_en && rd_empty;
endmodule
