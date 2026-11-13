`timescale 1ns/1ps
// Independent fixed feedforward controller. No error-microphone input exists.
// 24-bit ADC/coefficient words, signed full-product 64-bit MAC, Q0.16 ramp,
// final nearest/ties-even rounding. Polarity and operating gain are in coefs.
// Output is a pulse with no backpressure; board integration must schedule the
// result at the next audio-frame boundary and report transport faults here.
module reference_only_fir_core #(
  parameter int TAPS = 256,
  parameter int AW = (TAPS < 2) ? 1 : $clog2(TAPS)
) (
  input  logic clk, rst_n,
  input  logic load_begin, coef_we,
  input  logic [AW-1:0] coef_addr,
  input  logic signed [23:0] coef_data,
  input  logic [AW-1:0] coef_read_addr,
  output logic signed [23:0] coef_read_data,
  input  logic [5:0] cfg_fraction,
  input  logic [16:0] cfg_ramp_step,
  input  logic [23:0] cfg_limit, cfg_guard,
  input  logic sample_valid,
  output logic sample_ready,
  input  logic signed [23:0] reference_in,
  input  logic transport_fault, stop,
  output logic signed [23:0] command_out,
  output logic command_valid, limited,
  output logic loaded, busy,
  output logic [4:0] faults
);
  // Fault bits: 0 raw reference rail, 1 pre-limiter DAC guard,
  // 2 transport, 3 configuration/protocol, 4 operator stop. Reset to recover.
  localparam logic [AW-1:0] LAST = AW'(TAPS-1);
  localparam logic [AW:0] COUNT = (AW+1)'(TAPS);
  typedef enum logic [2:0] {IDLE, READ_TAP, MAC, SCALE_INIT, SCALE, ROUND, OUTPUT_COMMAND} state_t;
  state_t state;
  // Let synthesis choose the coefficient storage alongside the DSP operand
  // register; history explicitly uses BRAM with masked stale entries.
  logic signed [23:0] coefficients [0:TAPS-1];
  (* ram_style = "block" *) logic signed [23:0] history [0:TAPS-1];
  logic [AW-1:0] head, rd, tap;
  logic [AW:0] valid_count, load_count;
  logic loading;
  logic signed [23:0] cq, xq;
  logic signed [23:0] active_xq;
  logic signed [47:0] product;
  logic signed [63:0] accumulator;
  logic [5:0] fraction;
  logic [16:0] ramp, ramp_step, scale_bits;
  logic [23:0] limit_q, guard_q;
  logic signed [81:0] scale_term, scale_acc;
  logic [4:0] scale_index;
  logic signed [81:0] rounded;
  logic signed [63:0] rounded_q;
  logic [4:0] external_faults;
  logic coef_write_ok, history_write_ok;

  assign active_xq = ({1'b0,tap}<valid_count) ? xq : 24'sd0;
  assign product = cq * active_xq;
  assign busy = state != IDLE;
  assign sample_ready = (state == IDLE) && loaded && !(|faults) &&
                        !load_begin && !coef_we && !transport_fault && !stop;
  assign external_faults = {stop,1'b0,transport_fault,2'b00};
  assign coef_write_ok = rst_n && !(|faults) && !(|external_faults) &&
                        !load_begin && coef_we && state==IDLE && loading &&
                        {1'b0,coef_addr}==load_count && {1'b0,coef_addr}<COUNT;
  assign history_write_ok = rst_n && sample_valid && sample_ready &&
                           reference_in!=24'sh7fffff && reference_in!=24'sh800000;
  // Keep BRAM read registers separate from control resets. Stale/uninitialized
  // history is masked by valid_count before multiplication, not by RAM clearing.
  always_ff @(posedge clk) begin
    if (coef_write_ok) coefficients[coef_addr]<=coef_data;
    if (history_write_ok) history[head]<=reference_in;
    cq<=coefficients[(state==IDLE) ? coef_read_addr : tap];
    xq<=history[rd];
  end
  assign coef_read_data=cq; // Actual bank, synchronous and meaningful while idle.

  function automatic logic signed [81:0] round_even(
    input logic signed [81:0] value, input logic [5:0] shift
  );
    logic [81:0] magnitude, quotient, remainder, half;
    begin
      magnitude = value[81] ? $unsigned(-value) : $unsigned(value);
      quotient = magnitude >> shift;
      remainder = magnitude & ~( {82{1'b1}} << shift );
      half = 82'd1 << (shift-1'b1);
      if ((remainder > half) || ((remainder == half) && quotient[0]))
        quotient = quotient + 1'b1;
      round_even = value[81] ? -$signed(quotient) : $signed(quotient);
    end
  endfunction
  assign rounded = round_even(scale_acc, fraction + 6'd16);

  // Registered reads, one multiplier and 17-cycle shift/add ramp scaling.
  // No per-product truncation and no 64x17 combinational gain multiplier.
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      state<=IDLE;loaded<=0;loading<=0;load_count<=0;valid_count<=0;
      head<=0;rd<=0;tap<=0;accumulator<=0;
      fraction<=0;ramp<=0;ramp_step<=0;limit_q<=0;guard_q<=0;
      scale_bits<=0;scale_index<=0;scale_term<=0;scale_acc<=0;rounded_q<=0;
      command_out<=0;command_valid<=0;limited<=0;faults<=0;
    end else begin
      command_valid<=0;limited<=0;
      if ((|faults) || (|external_faults)) begin
        faults<=faults | external_faults;command_out<=0;state<=IDLE;
        // Abort a pending transaction. No stale command may escape after mute.
      end else if ((load_begin && (coef_we || state!=IDLE)) ||
                   (coef_we && (state!=IDLE || !loading ||
                                {1'b0,coef_addr}!=load_count || {1'b0,coef_addr}>=COUNT))) begin
        faults[3]<=1;command_out<=0;state<=IDLE;loaded<=0;loading<=0;
      end else if (load_begin) begin
        loaded<=0;loading<=0;valid_count<=0;head<=0;ramp<=0;command_out<=0;
        if (cfg_fraction>30 || cfg_ramp_step==0 || cfg_ramp_step>65536 ||
            cfg_limit==0 || cfg_limit>8388607 || cfg_guard==0 || cfg_guard>8388607) begin
          faults[3]<=1;
        end else begin
          fraction<=cfg_fraction;ramp_step<=cfg_ramp_step;
          limit_q<=cfg_limit;guard_q<=cfg_guard;load_count<=0;loading<=1;
        end
      end else if (coef_we) begin
        load_count<=load_count+1'b1;
        if (coef_addr==LAST) begin loaded<=1;loading<=0;end
      end else begin
        case (state)
          IDLE: if (sample_valid && sample_ready) begin
            if (reference_in==24'sh7fffff || reference_in==24'sh800000) begin
              faults[0]<=1;command_out<=0;command_valid<=1;
            end else begin
              rd<=head;tap<=0;accumulator<=0;
              head<=(head==LAST)?'0:head+1'b1;
              if (valid_count<COUNT) valid_count<=valid_count+1'b1;
              ramp <= (ramp_step >= 17'd65536-ramp) ? 17'd65536 : ramp+ramp_step;
              state<=READ_TAP;
            end
          end
          READ_TAP: begin
            state<=MAC;
          end
          MAC: begin
            accumulator<=accumulator+{{16{product[47]}},product};
            if (tap==LAST) state<=SCALE_INIT;
            else begin tap<=tap+1'b1;rd<=(rd==0)?LAST:rd-1'b1;state<=READ_TAP;end
          end
          SCALE_INIT: begin
            scale_acc<=0;scale_term<={{18{accumulator[63]}},accumulator};
            scale_bits<=ramp;scale_index<=0;state<=SCALE;
          end
          SCALE: begin
            if (scale_bits[0]) scale_acc<=scale_acc+scale_term;
            scale_term<=scale_term<<<1;scale_bits<=scale_bits>>1;
            if (scale_index==16) state<=ROUND;
            else scale_index<=scale_index+1'b1;
          end
          ROUND: begin
            // TAPS<=1050 bounds the final value strictly within signed64.
            // Register rounding separately from guard/limiter comparisons.
            rounded_q<=rounded[63:0];state<=OUTPUT_COMMAND;
          end
          OUTPUT_COMMAND: begin
            command_valid<=1;state<=IDLE;
            if (rounded_q >= $signed({40'd0,guard_q}) || rounded_q <= -$signed({40'd0,guard_q})) begin
              faults[1]<=1;command_out<=0;
            end else if (rounded_q > $signed({40'd0,limit_q})) begin
              command_out<=$signed(limit_q);limited<=1;
            end else if (rounded_q < -$signed({40'd0,limit_q})) begin
              command_out<=-$signed(limit_q);limited<=1;
            end else command_out<=rounded_q[23:0];
          end
          default: begin faults[3]<=1;state<=IDLE;command_out<=0;end
        endcase
      end
    end
  end
  initial begin
    if (TAPS<1 || TAPS>1050) $fatal(1,"reference_only_fir_core supports 1..1050 taps");
  end
`ifndef SYNTHESIS
  always_ff @(posedge clk) begin
    if (rst_n && state==ROUND && !(|faults) && !(|external_faults))
      assert (rounded[81:64]=={18{rounded[63]}})
        else $fatal(1,"rounded value violates signed64 bound");
  end
`endif
endmodule
