`timescale 1ns/1ps
// Register-driven stimulus adapter for fxlms_closed_loop_stream.sv
// (zu15mini's Phase 4 digital closed-loop wrapper, reused unmodified --
// see docs/kr260_axil_live_anc_port.md). zu15mini feeds that wrapper's
// AXI-stream slave port from axi_dma; this project deliberately has no
// DMA at all (plain AXI4-Lite registers only, after this project's own
// history of DMA/BRAM-scanner reliability problems), and Phase 4 doesn't
// need real-time audio-rate delivery anyway -- only Phase 5's live path
// is I2S-clocked. So this module presents exactly one AXI-stream beat per
// software-triggered doorbell pulse, and captures the one-beat result
// back into plain polled registers (result_count increments once per
// completed sample, the same "poll until it changes" idiom already used
// for id_completed).
module axil_phase4_bridge #(
  parameter int DW = 24
) (
  input  logic clk,
  input  logic rst_n,

  // From kr260_axil_regs.sv: staged x[n]/d[n] plus a pre-formed one-cycle
  // commit pulse (kr260_axil_regs.sv pulses this itself off a genuine
  // AXI4-Lite write-handshake, same pattern as heartbeat/load_shat --
  // see its header on why that's safe here). A pulse arriving while a
  // previous sample is still in flight (state != IDLE) is simply ignored;
  // software is expected to wait for result_count to advance first.
  input  logic signed [DW-1:0] x_in,
  input  logic signed [DW-1:0] d_in,
  input  logic                 sample_commit,

  // To kr260_axil_regs.sv: last completed result plus a monotonically
  // incrementing counter software polls for completion.
  output logic signed [DW-1:0] y_out,
  output logic signed [DW-1:0] e_out,
  output logic [31:0]          result_count,

  // AXI-stream master into fxlms_closed_loop_stream.sv's s_* slave port.
  output logic [63:0] s_tdata,
  output logic         s_tvalid,
  input  logic         s_tready,
  // AXI-stream slave from fxlms_closed_loop_stream.sv's m_* master port.
  input  logic [63:0] m_tdata,
  input  logic         m_tvalid,
  output logic         m_tready
);
  assign s_tdata  = {{(64-2*DW){1'b0}}, d_in, x_in};
  assign m_tready = 1'b1; // always ready -- one beat at a time, never backpressures

  typedef enum logic [1:0] {IDLE, PRESENT} state_t;
  state_t state;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state <= IDLE;
      s_tvalid <= 1'b0;
      y_out <= '0; e_out <= '0; result_count <= '0;
    end else begin
      case (state)
        IDLE: begin
          // sample_commit is already a single-cycle pulse from
          // kr260_axil_regs.sv (x_in/d_in are latched stable there before
          // the commit pulse fires), so a plain level check is enough.
          if (sample_commit) begin
            s_tvalid <= 1'b1;
            state <= PRESENT;
          end
        end
        PRESENT: begin
          if (s_tvalid && s_tready) begin
            s_tvalid <= 1'b0;
            state <= IDLE;
          end
        end
        default: state <= IDLE;
      endcase

      if (m_tvalid) begin
        y_out <= $signed(m_tdata[DW-1:0]);
        e_out <= $signed(m_tdata[2*DW-1:DW]);
        result_count <= result_count + 1'b1;
      end
    end
  end
endmodule
