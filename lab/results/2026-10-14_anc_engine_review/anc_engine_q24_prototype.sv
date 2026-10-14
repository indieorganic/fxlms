// REVIEW PROTOTYPE ONLY: Q24 weights; not built or deployed to hardware.
`timescale 1ns/1ps
// Derivative of anc-engine dccd0f13, Copyright 2026 Shahir Ahmed.
// SPDX-License-Identifier: Apache-2.0
// License/NOTICE and unmodified C reference: third_party/anc-engine/.
// Q15 audio, parameterized weight precision, upstream normalization/differencing/watchdogs.
// Port changes: configurable long filters, 64-bit filtered-x accumulator,
// Q23 boundary conversion, serial/pipelined BRAM processing and debug reads.
module anc_engine_core #(
  parameter integer TAPS=1024, SHAT_TAPS=750, FS_HZ=24000,
  // Long correlated histories need a smaller step than the 32-tap default.
  parameter integer WEIGHT_Q=24, GRAD_SHIFT=(TAPS>32 ? 34 : 29)-(WEIGHT_Q-14)
) (
  input logic clk, rst_n, start_anc, sample_tick,
  input logic load_shat,
  input logic [9:0] shat_addr,
  input logic signed [23:0] shat_data, x_in, err_in,
  input logic [9:0] debug_addr,
  output logic [23:0] debug_data,
  output logic idle, y_valid,
  output logic signed [23:0] y_out
);
  localparam integer AW=$clog2(TAPS);
  typedef enum logic [4:0] {CLEAR, READY, FIR, ROUND_FX, DIFF_FX,
    POWER, NORM, OUT_POWER, WATCH, UPDATE, CLEAR_W, DONE} state_t;
  state_t state;
  logic clear_path;
  (* ram_style="block" *) logic signed [15:0] x_hist[0:TAPS-1], fxd_hist[0:TAPS-1];
  (* ram_style="block" *) logic signed [15:0] shat[0:SHAT_TAPS-1];
  (* ram_style="block" *) logic signed [31:0] weights[0:TAPS-1];
  logic [AW-1:0] ptr, clear_idx;
  integer issue, consumed;
  logic rd_valid;
  logic signed [15:0] x_q, s_q, f_q, ref_q, err_q, fx, fx_prev, err_prev, fxd, ed, y16;
  logic signed [31:0] w_q;
  logic signed [63:0] acc_s, acc_y;
  logic signed [31:0] fxd_pow, x_pow, e_pow, y_pow, norm_shift;
  logic [31:0] sat_out, sat_aux, w_clamps, wd_trips, sup_trips, sample_count;
  logic [31:0] fast_over, slow_over, sup_over, wd_mute;
  logic [2:0] uv;
  logic [AW-1:0] ua0, ua1, ua2;
  logic signed [31:0] uw1, uw2, prod, dw_q;
  logic signed [63:0] rounded_s, rounded_y, grad, rounded_grad, weight_next;
  logic signed [31:0] fx_diff, err_diff, sq_fx, sq_x, sq_e, sq_y;
  logic [31:0] fast_next, slow_next, sup_next;
  logic signed [31:0] debug_word;
  integer lg, norm_next;
  assign idle = state == READY;
  assign rounded_s = (acc_s + 64'sd16384) >>> 15;
  assign rounded_y = (acc_y + (64'sd1 << (WEIGHT_Q-1))) >>> WEIGHT_Q;
  assign fx_diff = $signed(fx) - $signed(fx_prev);
  assign err_diff = $signed(err_q) - $signed(err_prev);
  assign sq_fx = $signed(fxd)*$signed(fxd);
  assign sq_x = $signed(ref_q)*$signed(ref_q);
  assign sq_e = $signed(err_q)*$signed(err_q);
  assign sq_y = $signed(y16)*$signed(y16);
  assign grad = $signed(prod) * 64'sd24576;
  assign rounded_grad = (grad + (64'sd1 << (GRAD_SHIFT-1+norm_shift))) >>> (GRAD_SHIFT+norm_shift);
  assign weight_next = $signed(uw2) - $signed(dw_q);

  function automatic logic signed [15:0] sat16(input logic signed [63:0] v);
    if(v>32767) sat16=32767;
    else if(v< -32768) sat16=-32768;
    else sat16=v[15:0];
  endfunction
  function automatic logic clipped(input logic signed [63:0] v);
    clipped=(v>32767 || v< -32768);
  endfunction
  always_comb begin
    lg=0;
    for(integer b=0;b<31;b=b+1) if(fxd_pow[b]) lg=b;
    norm_next=lg-21;
    if(norm_next< -3) norm_next=-3;
    if(norm_next>8) norm_next=8;
    fast_next=0; slow_next=0; sup_next=0;
    if(x_pow>65536) begin
      if(e_pow>x_pow) sup_next=sup_over+1;
      if(({1'b0,y_pow}<<1)>{1'b0,e_pow}) begin
        if((e_pow>>>3)>x_pow) fast_next=fast_over+1;
        if((e_pow>>>2)>x_pow) slow_next=slow_over+1;
      end
    end
    // 750..773: pairs of low24/high8 words for 12 32-bit counters.
    // Does not depend on mode; tools can read a stopped run without restarting it.
    case ((debug_addr-10'd750)>>1)
      0: debug_word=$signed(sat_out);
      1: debug_word=$signed(sat_aux);
      2: debug_word=$signed(w_clamps);
      3: debug_word=$signed(wd_trips);
      4: debug_word=$signed(wd_mute);
      5: debug_word=fxd_pow;
      6: debug_word=x_pow;
      7: debug_word=e_pow;
      8: debug_word=norm_shift;
      9: debug_word=$signed(sup_trips);
      10: debug_word=y_pow;
      11: debug_word=$signed(sample_count);
      default: debug_word=0;
    endcase
    debug_data=debug_addr[0] ? {16'b0,debug_word[31:24]} : debug_word[23:0];
  end

  // One explicit RAM write port; clear and host upload are mutually exclusive.
  always_ff @(posedge clk) begin
    if(rst_n && state==CLEAR && clear_path && clear_idx<SHAT_TAPS)
      shat[clear_idx]<=0;
    else if(rst_n && load_shat && idle && shat_addr<SHAT_TAPS)
      shat[shat_addr]<=shat_data[23:8];
  end
  always_ff @(posedge clk) begin
    if(!rst_n) begin
      state<=CLEAR; clear_idx<=0; clear_path<=1;
      y_valid<=0; y_out<=0; ptr<=0; issue<=0; consumed<=0; rd_valid<=0; uv<=0;
      acc_s<=0; acc_y<=0; fx<=0; fxd<=0; ed<=0; ref_q<=0; err_q<=0; y16<=0;
      fx_prev<=0; err_prev<=0; fxd_pow<=2097152; x_pow<=0; e_pow<=0; y_pow<=0;
      norm_shift<=0; fast_over<=0; slow_over<=0; sup_over<=0; wd_mute<=0;
      sat_out<=0; sat_aux<=0; w_clamps<=0; wd_trips<=0; sup_trips<=0; sample_count<=0;
    end else begin
      y_valid<=0;
      case(state)
        CLEAR: begin
          x_hist[clear_idx]<=0; fxd_hist[clear_idx]<=0; weights[clear_idx]<=0;
          if(clear_idx==TAPS-1) begin state<=READY; clear_path<=0; end
          else clear_idx<=clear_idx+1'b1;
        end
        READY: begin
          if(start_anc) begin
            state<=CLEAR; clear_idx<=0; ptr<=0;
            fx_prev<=0; err_prev<=0; fxd_pow<=2097152; x_pow<=0; e_pow<=0; y_pow<=0;
            norm_shift<=0; fast_over<=0; slow_over<=0; sup_over<=0; wd_mute<=0;
            sat_out<=0; sat_aux<=0; w_clamps<=0; wd_trips<=0; sup_trips<=0; sample_count<=0;
            y_out<=0;
          end else if(sample_tick) begin
            ptr<=ptr+1'b1;
            x_hist[ptr+1'b1]<=x_in[23:8]; ref_q<=x_in[23:8]; err_q<=err_in[23:8];
            issue<=0; consumed<=0; rd_valid<=0; acc_s<=0; acc_y<=0; state<=FIR;
          end
        end
        FIR: begin
          rd_valid<=issue<TAPS;
          if(issue<TAPS) begin
            x_q<=x_hist[AW'(ptr-issue)]; w_q<=weights[issue];
            if(issue<SHAT_TAPS) s_q<=shat[issue]; else s_q<=0;
            issue<=issue+1;
          end
          if(rd_valid) begin
            acc_s<=acc_s+$signed(s_q)*$signed(x_q);
            acc_y<=acc_y+$signed(w_q)*$signed(x_q);
            consumed<=consumed+1;
            if(consumed==TAPS-1) state<=ROUND_FX;
          end
        end
        ROUND_FX: begin
          fx<=sat16(rounded_s); sat_aux<=sat_aux+32'(clipped(rounded_s));
          y16<=sat16(rounded_y); sat_out<=sat_out+32'(clipped(rounded_y));
          state<=DIFF_FX;
        end
        DIFF_FX: begin
          fxd<=sat16(64'(fx_diff)); fxd_hist[ptr]<=sat16(64'(fx_diff));
          fx_prev<=fx; sat_aux<=sat_aux+32'(clipped(64'(fx_diff))); state<=POWER;
        end
        POWER: begin
          if(sq_fx>fxd_pow) fxd_pow<=fxd_pow+((sq_fx-fxd_pow)>>>4);
          else fxd_pow<=fxd_pow-((fxd_pow-sq_fx)>>>7);
          x_pow<=x_pow+((sq_x-x_pow)>>>6); e_pow<=e_pow+((sq_e-e_pow)>>>6);
          state<=NORM;
        end
        NORM: begin norm_shift<=norm_next; state<=OUT_POWER; end
        OUT_POWER: begin y_pow<=y_pow+((sq_y-y_pow)>>>6); state<=WATCH; end
        WATCH: begin
          if(wd_mute!=0) begin wd_mute<=wd_mute-1; y16<=0; state<=DONE; end
          else begin
            fast_over<=fast_next; slow_over<=slow_next; sup_over<=sup_next;
            if(fast_next>=FS_HZ/250 || slow_next>=FS_HZ/20) begin
              wd_trips<=wd_trips+1; fast_over<=0; slow_over<=0; sup_over<=0;
              wd_mute<=FS_HZ/4; y16<=0; clear_idx<=0; state<=CLEAR_W;
            end else if(sup_next>=FS_HZ) begin
              sup_trips<=sup_trips+1; sup_over<=0; clear_idx<=0; state<=CLEAR_W;
            end else begin
              ed<=sat16(64'(err_diff)); sat_aux<=sat_aux+32'(clipped(64'(err_diff)));
              issue<=0; uv<=0; state<=UPDATE;
            end
          end
        end
        UPDATE: begin
          // Synchronous read, multiply, rounded shift, clamped write pipeline.
          uv<={uv[1:0],(issue<TAPS)};
          if(issue<TAPS) begin
            f_q<=fxd_hist[AW'(ptr-issue)]; w_q<=weights[issue]; ua0<=AW'(issue);
            issue<=issue+1;
          end
          if(uv[0]) begin prod<=$signed(ed)*$signed(f_q); uw1<=w_q; ua1<=ua0; end
          if(uv[1]) begin dw_q<=rounded_grad[31:0]; uw2<=uw1; ua2<=ua1; end
          if(uv[2]) begin
            if(weight_next>(64'sd4 << WEIGHT_Q)) begin weights[ua2]<=32'(64'sd4 << WEIGHT_Q); w_clamps<=w_clamps+1; end
            else if(weight_next< -(64'sd4 << WEIGHT_Q)) begin weights[ua2]<=-32'(64'sd4 << WEIGHT_Q); w_clamps<=w_clamps+1; end
            else weights[ua2]<=weight_next[31:0];
            if(ua2==TAPS-1) state<=DONE;
          end
        end
        CLEAR_W: begin
          weights[clear_idx]<=0;
          if(clear_idx==TAPS-1) state<=DONE; else clear_idx<=clear_idx+1'b1;
        end
        DONE: begin
          err_prev<=err_q; sample_count<=sample_count+1;
          y_out<={y16,8'b0}; y_valid<=1; state<=READY;
        end
        default: state<=CLEAR;
      endcase
    end
  end
endmodule
