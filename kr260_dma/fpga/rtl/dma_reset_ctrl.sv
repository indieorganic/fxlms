`timescale 1ns/1ps

// DMA-only reset controller.
//
// Reset assertion is asynchronous so the board push button remains useful if
// AXI traffic is stalled.  Deassertion is synchronized to the DMA clock to
// prevent recovery/removal violations at the AXI DMA reset input.
module dma_reset_ctrl #(
  parameter int unsigned RELEASE_STAGES = 4
) (
  input  logic clk,
  input  logic base_resetn,
  input  logic reset_btn_n,
  input  logic sw_reset,
  output logic dma_resetn
);

  (* ASYNC_REG = "TRUE" *) logic [RELEASE_STAGES-1:0] release_sync;
  wire reset_request = !base_resetn || !reset_btn_n || sw_reset;

  always_ff @(posedge clk or posedge reset_request) begin
    if (reset_request)
      release_sync <= '0;
    else
      release_sync <= {release_sync[RELEASE_STAGES-2:0], 1'b1};
  end

  assign dma_resetn = release_sync[RELEASE_STAGES-1];

endmodule
