module anc_fxlms_24k_bram #(
  parameter int DW = 24,
  parameter int Q  = 23,
  parameter int PATH_LEN = 750,
  parameter int CTRL_LEN = 1050,
  parameter logic signed [DW-1:0] MU_ID_Q23  = 24'sd838861,
  parameter logic signed [DW-1:0] MU_ANC_Q23 = 24'sd280,
  parameter int EPSILON  = 64'd1,
  parameter int PWR_SHIFT = 23
)(
  input  logic clk,
  input  logic rst_n,
  input  logic sample_tick,

  input  logic start_id,
  input  logic start_anc,
  input  logic load_shat,
  input  logic [$clog2(PATH_LEN)-1:0] shat_load_addr,
  input  logic signed [DW-1:0] shat_load_data,
  output logic id_done, // One-cycle pulse for each completed identification sample.
  input logic [$clog2(PATH_LEN)-1:0] shat_read_addr,
  output logic signed [DW-1:0] shat_read_data,
  output logic anc_active,
  output logic idle,

  input  logic signed [DW-1:0] probe_in,
  input  logic signed [DW-1:0] mic_in,

  input  logic signed [DW-1:0] x_in,
  input  logic signed [DW-1:0] err_in,
  // Phase 4: a real secondary-path model needs many cycles to turn the
  // core's own y_out into err_in, unlike Phase 3's replay wrapper, which
  // already has err_in latched and stable long before ANC_DOT even starts.
  // Tie high for that pre-latched case (exactly today's behavior,
  // ANC_ERR_WAIT below is entered and left the same cycle); drive low
  // until a downstream secondary-path model asserts it once err_in is
  // actually valid.
  input  logic err_valid,

  output logic signed [DW-1:0] y_out,
  output logic y_valid
);

  // ---------------------------
  // BRAM memories
  // ---------------------------
  logic signed [DW-1:0] u_hist   [0:PATH_LEN-1];
  logic signed [DW-1:0] shat     [0:PATH_LEN-1];
  initial begin
    if (DW != 24 || PATH_LEN < 2 || CTRL_LEN < PATH_LEN || CTRL_LEN % 2)
      $fatal(1,"FxLMS requires Q1.23, PATH_LEN>=2, even CTRL_LEN>=PATH_LEN");
  end
  logic signed [DW-1:0] x_hist   [0:CTRL_LEN-1];
  logic signed [DW-1:0] xf_hist  [0:CTRL_LEN-1];
  logic signed [DW-1:0] w_ctrl   [0:CTRL_LEN-1];

  // pointers
  logic [$clog2(PATH_LEN)-1:0] u_wr_ptr;
  logic [$clog2(CTRL_LEN)-1:0] x_wr_ptr;
  logic [$clog2(CTRL_LEN)-1:0] xf_wr_ptr;
  // FSM
  typedef enum logic [3:0] {
    IDLE, DONE,
    ID_DIV_WAIT,
    ID_DIV_LATCH,
    ID_DOT, ID_ERR, ID_UPDATE,
    ANC_DOT, ANC_ERR_WAIT, ANC_ERR, ANC_UPDATE
  } st_t;

  st_t st;

  // A caller must not assert sample_tick while the core is busy: sample_tick
  // is only consumed in the IDLE state, so a tick that arrives mid-sample is
  // silently dropped and the core stalls waiting for another one that never
  // comes. Expose the true busy/idle status so a streaming wrapper can gate
  // its own readiness on it instead of inferring completion from y_valid,
  // which pulses once y_out is ready but well before the coefficient-update
  // phase (ANC_UPDATE, or ID_ERR..ID_UPDATE) finishes and the core
  // actually returns to IDLE.
  assign idle = (st == IDLE);

  logic [$clog2(CTRL_LEN):0] idx;
  logic signed [63:0] acc;
  logic signed [63:0] acc_y;
  logic signed [63:0] acc_xf;

  logic signed [63:0] pwr_acc;

  logic signed [63:0] pwr_next;
  logic signed [63:0] norm_gain_q23;
  logic signed [63:0] y_term, xf_term;

  logic signed [DW-1:0] zhat, eid, mic_latched;
  assign shat_read_data = (shat_read_addr < PATH_LEN) ? shat[shat_read_addr] : '0;
  logic signed [DW-1:0] y_reg, xf_reg;
  logic signed [DW-1:0] e_reg;

  // ---------------------------
  // Shared MAC lanes
  // ---------------------------
  // Two registered signed DW x DW multiply lanes, shared by every dot
  // product and coefficient update in the FSM below: mac{0,1}_a/b are
  // combinational (blocking-assigned inside whichever state uses them,
  // exactly like the existing addr/addr_next scratch variables), and
  // mac{0,1}_raw is the ONE registered product, valid one cycle after its
  // operands are set. No shift or saturation is applied inside a lane --
  // each call site applies whatever its original inline code applied
  // (some sites shift without saturating; others saturate every term),
  // now reading a registered product instead of a live one. This breaks
  // every combinational multiply chain into single-multiply pipeline
  // stages, which is what actually removes the nested-multiply critical
  // path noted in docs/two_shared_macs_fxlms_plan.md.
  logic signed [DW-1:0] mac0_a, mac0_b, mac1_a, mac1_b;
  logic signed [63:0]   mac0_raw, mac1_raw;

  // ID_UPDATE's second multiply (norm_gain_q23 * prod_q23) is NOT a DW x DW
  // sample product: both operands are the 64-bit intermediates the
  // original code used, and norm_gain_q23 in particular can legitimately
  // exceed 24-bit range (a near-zero accumulated power drives the
  // normalized gain very large). Forcing this through a 24-bit shared lane
  // would silently truncate it and break bit-exactness, and widening both
  // shared lanes to 64 bits just for this one case would give away most of
  // the DSP savings the refactor is for. It is kept as one dedicated wide
  // multiplier instead -- three registered multipliers total (two narrow,
  // shared across every other state; one wide, used only here), still far
  // fewer than the current design's multiple per-state inline multiplies.
  logic signed [63:0] gain_mul_a, gain_mul_b, gain_mul_raw;

  // 3-stage sub-sequencer shared by ID_UPDATE and ANC_UPDATE (mutually
  // exclusive states): 0 = load stage-1 operands, 1 = load stage-2
  // operands from stage-1's registered result, 2 = write back from
  // stage-2's registered result.
  logic [1:0] upd_stage;

  // ---------------------------
  // helpers
  // ---------------------------


  parameter int SAMPLE_W = 24;
  parameter int FRAC_W   = 23;
  typedef logic signed [SAMPLE_W-1:0] q23_t;

  function automatic q23_t sat24(input logic signed [63:0] x);
    logic signed [63:0] maxv, minv;
    begin
      maxv = 64'sd8388607;
      minv = -64'sd8388608;
      if (x > maxv)      sat24 = q23_t'(maxv[23:0]);
      else if (x < minv) sat24 = q23_t'(minv[23:0]);
      else               sat24 = q23_t'(x[23:0]);
    end
  endfunction



  function automatic int mod_addr(int base, int idx, int len);
    int tmp;
    begin
      tmp = base - idx - 1;
      if (tmp < 0) tmp = tmp + len;
      mod_addr = tmp;
    end
  endfunction


  parameter int DATA_W   = 24;
  parameter int COEF_W   = 24;
  parameter int ACC_W    = 64;
  parameter int MU_W     = 24;


  function automatic logic signed [COEF_W-1:0] satcoef(input logic signed [ACC_W-1:0] x);
    logic signed [ACC_W-1:0] maxv, minv;
    begin
      maxv = (64'sd1 <<< (COEF_W-1)) - 1;
      minv = - (64'sd1 <<< (COEF_W-1));
      if (x > maxv)      satcoef = maxv[COEF_W-1:0];
      else if (x < minv) satcoef = minv[COEF_W-1:0];
      else               satcoef = x[COEF_W-1:0];
    end
  endfunction


   integer i, addr, addr_next;

   reg div_start;
   wire div_busy, div_done, div_valid;
   wire [63:0] gain_q23;

   nlms_gain_div_q23 u_gain_div (
      .clk            (clk),
      .rst_n          (rst_n),
      .start          (div_start),
      .mu_q23         (MU_ID_Q23),
      .pwr_q23        (pwr_acc),
      .busy           (div_busy),
      .done           (div_done),
      .valid          (div_valid),
      .divide_by_zero (),
      .gain_q23       (gain_q23)
   );



  // ---------------------------
  // main FSM
  // ---------------------------
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      st <= IDLE;
      u_wr_ptr <= 0;
      x_wr_ptr <= 0;
      xf_wr_ptr <= 0;
	      y_valid <= 0;
	      id_done <= 0;
	      anc_active <= 0;
	      div_start <= 1'b0;
	      upd_stage <= 2'd0;

      for (i=0;i<PATH_LEN;i++) begin
        u_hist[i] <= '0;
        shat[i]   <= '0;
      end
      for (i=0;i<CTRL_LEN;i++) begin
        x_hist[i]  <= '0;
        xf_hist[i] <= '0;
        w_ctrl[i]  <= '0;
      end

    end else begin
      y_valid <= 0;
      id_done <= 0;

      if (load_shat && idle && shat_load_addr < PATH_LEN) begin
        shat[shat_load_addr] <= shat_load_data;
      end

      case (st)

      // ========================
      IDLE: begin
        if (start_id) begin
          anc_active <= 0;
          u_wr_ptr <= 0;
          for (i=0;i<PATH_LEN;i++) begin u_hist[i]<=0;shat[i]<=0;end
        end
        else if (start_anc) begin
          anc_active <= 1;
          // Preserve learned shat; establish a fresh ANC history epoch.
          x_wr_ptr<=0;xf_wr_ptr<=0;
          for(i=0;i<CTRL_LEN;i++) begin x_hist[i]<=0;xf_hist[i]<=0;w_ctrl[i]<=0;end
        end

        if (sample_tick && !start_id && !start_anc) begin
          if (!anc_active) begin
            // ID mode
            u_hist[u_wr_ptr] <= probe_in;
            mic_latched <= mic_in;
            pwr_acc <= 64'd1;
            u_wr_ptr <= (u_wr_ptr + 1) % PATH_LEN;

            idx <= 0;
            acc <= 0;
            st <= ID_DOT;
          end else if (anc_active) begin
            // ANC mode
            x_hist[x_wr_ptr] <= x_in;
            x_wr_ptr <= (x_wr_ptr + 1) % CTRL_LEN;

            idx <= 0;
            acc_y <= 0;
            acc_xf <= 0;
            st <= ANC_DOT;
          end
        end
      end



      // ========================
      // ID: dot(shat, u_hist). MAC0 loads tap idx's operands while
      // idx<PATH_LEN and accumulates tap idx-1's registered, Q23-shifted
      // (unsaturated -- matching the original's per-term treatment)
      // product while idx>=1: a 1-deep pipelined dot product needing
      // PATH_LEN+1 cycles (one fill, one drain) instead of PATH_LEN.
      ID_DOT: begin
        if (idx < PATH_LEN) begin
          addr = mod_addr(u_wr_ptr, idx, PATH_LEN);
          mac0_a = shat[idx];
          mac0_b = u_hist[addr];
          mac1_a = u_hist[idx];
          mac1_b = u_hist[idx];
        end
        if (idx >= 1) begin
          acc <= acc + (mac0_raw >>> 23);
          pwr_acc <= pwr_acc + (mac1_raw >>> PWR_SHIFT);
        end

        if (idx == PATH_LEN) begin
          idx  <= 0;
          st <= ID_ERR;
        end else idx++;
      end

      // Power is accumulated on MAC1 alongside ID_DOT on MAC0.
      // This preserves the integer sum and saves PATH_LEN+1 clocks.
      ID_ERR: begin
          zhat <= sat24(acc);
          eid <= sat24($signed(mic_latched) - $signed(sat24(acc)));
          div_start <= 1'b1;
          st <= ID_DIV_WAIT;
      end

      ID_DIV_WAIT: begin
          div_start <= 1'b0;
          if (div_valid) begin
            st <= ID_DIV_LATCH;
          end
      end

      ID_DIV_LATCH: begin
          norm_gain_q23 <= gain_q23;
          idx <= 0;
          upd_stage <= 2'd0;
          st <= ID_UPDATE;
      end


      // ========================
      // ID_UPDATE: shat[idx] += (norm_gain_q23 * ((eid*u_hist[addr])>>>23)) >>> 23,
      // one tap per 3 cycles. Stage 0 loads MAC0 with (eid, u_hist[addr]);
      // stage 1 loads the dedicated wide gain multiplier with
      // (norm_gain_q23, stage-0's registered result >>> 23) -- neither
      // intermediate is saturated. Unlike the legacy update, stage 2
      // rounds the final increment to nearest (ties toward +infinity) before
      // saturating the shat write. This avoids a systematic -0.5 LSB/tap bias.
      ID_UPDATE: begin
        case (upd_stage)
          2'd0: begin
            addr = mod_addr(u_wr_ptr, idx, PATH_LEN);
            mac0_a = eid;
            mac0_b = u_hist[addr];
            upd_stage <= 2'd1;
          end
          2'd1: begin
            gain_mul_a = norm_gain_q23;
            gain_mul_b = (mac0_raw >>> 23);
            upd_stage <= 2'd2;
          end
          2'd2: begin
            shat[idx] <= satcoef($signed(shat[idx]) + ((gain_mul_raw + 64'sd4194304) >>> 23));
            if (idx == PATH_LEN-1) begin
              st <= DONE;
            end else begin
              idx <= idx + 1;
              upd_stage <= 2'd0;
            end
          end
        endcase
      end

      DONE: begin
          if (!anc_active) id_done <= 1'b1;
          st <= IDLE;
      end

      // ========================
      // ANC: compute y = dot(w, x) and xf = dot(shat, x) in one pass, one
      // tap per cycle. MAC0 loads the y-term (w_ctrl[idx]*x_hist[addr])
      // while idx<CTRL_LEN; MAC1 loads the xf-term (shat[idx]*x_hist[addr])
      // while idx<PATH_LEN (xf only sums the first PATH_LEN taps). Both
      // lanes accumulate their previous tap's registered, Q23-shifted,
      // per-term-SATURATED product while idx>=1 (xf additionally requires
      // idx<=PATH_LEN) -- the saturation mirrors mul_q23's per-call
      // saturation, since summing already-saturated terms one at a time
      // gives the identical 64-bit accumulator value as the original's
      // pairwise mul_q23()+mul_q23() sum (64-bit addition is associative;
      // only the per-term saturation, which this preserves, can change the
      // result). CTRL_LEN+1 cycles (one fill, one drain) instead of
      // CTRL_LEN/2.
      ANC_DOT: begin
        addr = mod_addr(x_wr_ptr, idx, CTRL_LEN);
        if (idx < CTRL_LEN) begin
          mac0_a = w_ctrl[idx];
          mac0_b = x_hist[addr];
        end
        if (idx < PATH_LEN) begin
          mac1_a = shat[idx];
          mac1_b = x_hist[addr];
        end

        y_term  = (idx >= 1) ? $signed(sat24(mac0_raw >>> 23)) : 64'sd0;
        xf_term = (idx >= 1 && idx <= PATH_LEN) ? $signed(sat24(mac1_raw >>> 23)) : 64'sd0;
        acc_y  <= acc_y  + y_term;
        acc_xf <= acc_xf + xf_term;

        if (idx == PATH_LEN) begin
          xf_reg <= sat24(acc_xf + xf_term);
          xf_hist[xf_wr_ptr] <= sat24(acc_xf + xf_term);
          xf_wr_ptr <= (xf_wr_ptr + 1) % CTRL_LEN;
        end

        if (idx == CTRL_LEN) begin
          y_reg <= sat24(acc_y + y_term);
          y_out <= sat24(acc_y + y_term);
          y_valid <= 1'b1;
          idx <= 0;
          // Go straight to ANC_ERR if err_valid is already asserted (true
          // throughout Phase 3, where err_valid is tied high and err_in is
          // already latched and stable) -- zero extra cycles, exactly the
          // original ANC_DOT->ANC_ERR timing. Otherwise wait in
          // ANC_ERR_WAIT for a downstream secondary-path model (Phase 4)
          // to actually produce err_in.
          st <= err_valid ? ANC_ERR : ANC_ERR_WAIT;
        end else idx <= idx + 1;
      end

      ANC_ERR_WAIT: begin
        if (err_valid) st <= ANC_ERR;
      end

      // ANC_ERR: latch err_in exactly one cycle after y_valid, matching
      // the original's ANC_DOT->ANC_ERR transition exactly. This is not
      // just cosmetic: the bit-exact regression testbench
      // (tb_anc_fxlms_24k_merged.sv) computes its closed-loop err_in in
      // response to observing y_valid, so it is only guaranteed valid
      // starting the cycle after y_valid fires, not the same cycle. The
      // real streaming wrapper (fxlms_replay_stream) holds err_in stable
      // for the whole sample regardless, so this costs it nothing.
      ANC_ERR: begin
        e_reg <= err_in;
        upd_stage <= 2'd0;
        st <= ANC_UPDATE;
      end

      // ========================
      // ANC_UPDATE: w_ctrl[k] += MU_ANC_Q23 * (e_reg * xf_hist[addr]) for
      // every tap 0..CTRL_LEN-1 uniformly (the original special-cased taps
      // 0/1 in ANC_ERR using live err_in instead of e_reg; since ANC_ERR
      // above latches e_reg from that same err_in one cycle after y_valid,
      // before any tap here runs, using e_reg uniformly for every tap is
      // bit-identical). Two taps per 3-cycle stage, mirroring the nested
      // mul_q23(MU_ANC_Q23, mul_q23(e_reg, xf_hist[addr])) calls exactly:
      // stage 0 computes+saturates err*xf for both taps (MAC0/MAC1);
      // stage 1 computes+saturates MU_ANC*stage-0 for both taps, reusing
      // the same lanes; stage 2 writes both w_ctrl entries.
      ANC_UPDATE: begin
        case (upd_stage)
          2'd0: begin
            addr      = mod_addr(xf_wr_ptr, idx,     CTRL_LEN);
            addr_next = mod_addr(xf_wr_ptr, idx + 1, CTRL_LEN);
            mac0_a = e_reg; mac0_b = xf_hist[addr];
            mac1_a = e_reg; mac1_b = xf_hist[addr_next];
            upd_stage <= 2'd1;
          end
          2'd1: begin
            mac0_a = MU_ANC_Q23; mac0_b = sat24(mac0_raw >>> 23);
            mac1_a = MU_ANC_Q23; mac1_b = sat24(mac1_raw >>> 23);
            upd_stage <= 2'd2;
          end
          2'd2: begin
            w_ctrl[idx]     <= satcoef($signed(w_ctrl[idx])     + sat24(mac0_raw >>> 23));
            w_ctrl[idx + 1] <= satcoef($signed(w_ctrl[idx + 1]) + sat24(mac1_raw >>> 23));
            if (idx == CTRL_LEN-2) begin
              st <= DONE;
            end else begin
              idx <= idx + 2;
              upd_stage <= 2'd0;
            end
          end
        endcase
      end

      endcase

      // Register this cycle's shared-MAC products, using whatever
      // mac{0,1}_a/b / gain_mul_a/b the case statement above just set
      // (states that don't use a given lane simply leave its operands
      // holding their previous value -- harmless, since nothing reads a
      // lane's registered product outside the states that loaded it).
      mac0_raw     <= mac0_a * mac0_b;
      mac1_raw     <= mac1_a * mac1_b;
      gain_mul_raw <= gain_mul_a * gain_mul_b;
    end
  end

endmodule
