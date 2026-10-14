`timescale 1ns/1ps
// Derivative of anc-engine dccd0f13, Copyright 2026 Shahir Ahmed.
// SPDX-License-Identifier: Apache-2.0
// License/NOTICE and unmodified C reference: third_party/anc-engine/.
// Q15 audio, configurable weight precision. FXE2 uses physical-error protection.
// Port changes: configurable long filters, 64-bit filtered-x accumulator,
// Q23 boundary conversion, serial/pipelined BRAM processing and debug reads.
module anc_engine_core #(
  parameter integer TAPS=1024, SHAT_TAPS=750, FS_HZ=24000,
  // Long correlated histories need a smaller step than the 32-tap default.
  parameter integer WEIGHT_Q=24,
  parameter integer GRAD_SHIFT=(TAPS>32 ? 34 : 29)-(WEIGHT_Q-14),
  parameter integer UPDATE_OBJECTIVE=0, // 0: FXE2 difference, 1: DC block + LP, 2: DC block
  parameter bit LEGACY_PROTECTION=0
) (
  input logic clk, rst_n, start_anc, sample_tick,
  input logic load_shat,
  input logic [9:0] shat_addr,
  input logic signed [23:0] shat_data, x_in, err_in,
  input logic [9:0] debug_addr,
  output logic [23:0] debug_data,
  output logic [23:0] path_read_data,
  output logic idle, y_valid,
  output logic signed [23:0] y_out
);
  logic [15:0] mu_q15;
  logic [31:0] nonzero_updates, max_update, weight_peak;
  // Reserved coefficient address 1000 sets mu; reset/start retain a deliberate
  // distinction: hardware reset restores default, start preserves configuration.
  always_ff @(posedge clk) begin
    if(!rst_n) mu_q15<=24576;
    else if(load_shat && idle && shat_addr==1000) mu_q15<=shat_data[15:0];
  end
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
  logic signed [31:0] dc_fx,dc_err,lp_fx,lp_err,hp_fx,hp_err,next_lp_fx,next_lp_err;
  logic [31:0] fast_next, slow_next, sup_next;
  logic signed [31:0] debug_word;
  integer lg, norm_next;
  assign idle = state == READY;
  assign rounded_s = (acc_s + 64'sd16384) >>> 15;
  assign rounded_y = (acc_y + (64'sd1 << (WEIGHT_Q-1))) >>> WEIGHT_Q;
  assign hp_fx=$signed(fx)-dc_fx;
  assign hp_err=$signed(err_q)-dc_err;
  assign next_lp_fx=lp_fx+((hp_fx-lp_fx)>>>2);
  assign next_lp_err=lp_err+((hp_err-lp_err)>>>2);
  assign fx_diff = UPDATE_OBJECTIVE==0 ? $signed(fx)-$signed(fx_prev) : UPDATE_OBJECTIVE==1 ? next_lp_fx : hp_fx;
  assign err_diff = UPDATE_OBJECTIVE==0 ? $signed(err_q)-$signed(err_prev) : UPDATE_OBJECTIVE==1 ? next_lp_err : hp_err;
  assign sq_fx = $signed(fxd)*$signed(fxd);
  assign sq_x = $signed(ref_q)*$signed(ref_q);
  assign sq_e = $signed(err_q)*$signed(err_q);
  assign sq_y = $signed(y16)*$signed(y16);
  assign grad = $signed(prod) * $signed({1'b0,mu_q15});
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
    if(LEGACY_PROTECTION && x_pow>65536) begin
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
      12: debug_word=$signed(nonzero_updates);
      13: debug_word=$signed(max_update);
      14: debug_word=$signed(weight_peak);
      15: debug_word=WEIGHT_Q;
      16: debug_word={16'b0,mu_q15};
      default: debug_word=0;
    endcase
    debug_data=debug_addr[0] ? {16'b0,debug_word[31:24]} : debug_word[23:0];
  end

  // True Q15 bank readback, expanded to its Q23 boundary representation.
  always_ff @(posedge clk) if(idle && debug_addr<SHAT_TAPS)
    path_read_data <= {shat[debug_addr],8'b0};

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
      fx_prev<=0; err_prev<=0; dc_fx<=0;dc_err<=0;lp_fx<=0;lp_err<=0; fxd_pow<=2097152; x_pow<=0; e_pow<=0; y_pow<=0;
      norm_shift<=0; fast_over<=0; slow_over<=0; sup_over<=0; wd_mute<=0;
      nonzero_updates<=0; max_update<=0; weight_peak<=0;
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
            fx_prev<=0; err_prev<=0; dc_fx<=0;dc_err<=0;lp_fx<=0;lp_err<=0; fxd_pow<=2097152; x_pow<=0; e_pow<=0; y_pow<=0;
            norm_shift<=0; fast_over<=0; slow_over<=0; sup_over<=0; wd_mute<=0;
            nonzero_updates<=0; max_update<=0; weight_peak<=0;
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
          dc_fx<=dc_fx+(hp_fx>>>8);lp_fx<=next_lp_fx;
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
              dc_err<=dc_err+(hp_err>>>8);lp_err<=next_lp_err;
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
            if(dw_q!=0) nonzero_updates<=nonzero_updates+1;
            if((dw_q<0 ? -dw_q : dw_q)>max_update)
              max_update<=dw_q<0 ? -dw_q : dw_q;
            if((weight_next<0 ? -weight_next : weight_next)>weight_peak)
              weight_peak<=32'((weight_next<0 ? -weight_next : weight_next)>(64'sd4<<WEIGHT_Q) ? (64'sd4<<WEIGHT_Q) : (weight_next<0 ? -weight_next : weight_next));
            if(weight_next>(64'sd4<<WEIGHT_Q)) begin weights[ua2]<=32'(64'sd4<<WEIGHT_Q); w_clamps<=w_clamps+1; end
            else if(weight_next< -(64'sd4<<WEIGHT_Q)) begin weights[ua2]<=-32'(64'sd4<<WEIGHT_Q); w_clamps<=w_clamps+1; end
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

// Audio-domain physical monitor. Baseline is collected with the DAC muted,
// before entering mode 6. A trip latches until DMA reset, independently of the
// algorithm's input gains or adaptation state. Telemetry freezes after mode 6.
module anc_engine_guard #(parameter integer FS_HZ=24000)(
  input logic clk, rst_n, enabled, active, frame,
  input logic limiter_active,
  input logic signed [23:0] ref_raw, err_raw, dac,
  output logic tripped,
  output logic [319:0] telemetry
);
  logic [31:0] xp, ep, hp, bx, be, bh, baseline_frames;
  logic [31:0] reason, peak_error, dac_active, peak_dac;
  logic [31:0] trip_frame, limiter_count;
  logic [31:0] frame_reason;
  logic [31:0] growth_count, hf_count, active_frames;
  logic was_active, seen_active;
  logic signed [15:0] prev_err;
  wire signed [15:0] x=ref_raw[23:8], e=err_raw[23:8];
  wire signed [16:0] delta=$signed(e)-$signed(prev_err);
  wire signed [15:0] h=delta>>>1;
  wire [31:0] xx=$signed(x)*$signed(x), ee=$signed(e)*$signed(e), hh=$signed(h)*$signed(h);
  wire [23:0] ae=err_raw[23] ? -err_raw : err_raw;
  wire [23:0] ad=dac[23] ? -dac : dac;
  wire [63:0] relative_error=ep*bx, relative_ref=be*xp;
  // Absolute growth AND a worsening baseline-normalized e/x ratio. A common
  // external noise burst should not look like controller instability.
  wire growth=({2'b0,ep}>{2'b0,be}*4) &&
              ({2'b0,relative_error}>({2'b0,relative_ref}<<2));
  wire hf_growth=({3'b0,hp}>({3'b0,bh}<<3)) && hp>1024 && hp>(ep>>2);
  always_comb begin
    frame_reason=0;
    if(!was_active && baseline_frames<FS_HZ) frame_reason[3]=1;
    if(ae>=24'd7549747) frame_reason[0]=1;
    if(active_frames>FS_HZ/10 && dac_active!=0) begin
      if(growth_count>=FS_HZ/50) frame_reason[1]=1;
      if(hf_count>=FS_HZ/250) frame_reason[2]=1;
    end
  end
  assign tripped=|reason;
  assign telemetry={limiter_count,trip_frame,bh,be,bx,baseline_frames,peak_dac,dac_active,peak_error,reason};
  function automatic [31:0] ema(input [31:0] a,b);
    ema=b>a ? a+((b-a)>>6) : a-((a-b)>>6);
  endfunction
  always_ff @(posedge clk) begin
    if(!rst_n) begin
      xp<=0;ep<=0;hp<=0;bx<=1;be<=1;bh<=1;baseline_frames<=0;
      reason<=0;trip_frame<=0;limiter_count<=0;peak_error<=0;dac_active<=0;peak_dac<=0;
      growth_count<=0;hf_count<=0;active_frames<=0;
      was_active<=0;seen_active<=0;prev_err<=0;
    end else begin
      if(enabled && active && limiter_active) limiter_count<=limiter_count+1;
      if(enabled && frame) begin
      was_active<=active;
      if(!active && !seen_active) begin
        xp<=ema(xp,xx);ep<=ema(ep,ee);hp<=ema(hp,hh);prev_err<=e;
        if(baseline_frames<FS_HZ*4) baseline_frames<=baseline_frames+1;
        bx<=xp>64 ? xp : 64;be<=ep>64 ? ep : 64;bh<=hp>64 ? hp : 64;
      end
      if(active) begin
        seen_active<=1; active_frames<=active_frames+1;
        xp<=ema(xp,xx);ep<=ema(ep,ee);hp<=ema(hp,hh);prev_err<=e;
        reason<=reason|frame_reason;
        if(reason==0 && frame_reason!=0) trip_frame<=active_frames;
        if(ae>peak_error) peak_error<={8'b0,ae};
        if(ad>peak_dac) peak_dac<={8'b0,ad};
        if(ad!=0) dac_active<=dac_active+1;
        // Raw near-clipping is always protected, even if DAC activity is zero.

        // Allow 100 ms settling, require actual output before growth tests.
        if(active_frames>FS_HZ/10 && dac_active!=0) begin
          growth_count<=growth ? growth_count+1 : 0;
          hf_count<=hf_growth ? hf_count+1 : 0;


        end
      end
      end
    end
  end
endmodule
