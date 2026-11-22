module anc_fxlms_24k_bram #(
  parameter int DW = 24,
  parameter int Q  = 23,
  parameter int PATH_LEN = 750,
  parameter int CTRL_LEN = 1050,
  parameter logic signed [DW-1:0] MU_ID_Q23  = 24'sd838861,
  parameter logic signed [DW-1:0] MU_ANC_Q23 = 24'sd280,
  parameter int EPSILON  = 64'd1,
  parameter int PWR_SHIFT = 23,
  // Optional normalized FxLMS (NLMS) for live ANC. With NLMS_ENABLE=0, or a
  // zero/negative anc_nlms_mu_q23 latched at start_anc, the ANC update is the
  // original bit-exact fixed-mu update. When active:
  //   P  = NLMS_EPS + sum_{k<CTRL_LEN} sat24(xf[k]*xf[k] >>> 23)  (exact running sum)
  //   g  = min(8388607, floor(floor(max(P,1024) ... see nlms_gain_div_q23) >>> (23-NLMS_GAIN_FRAC)))
  //   w += sat24(round(g * sat24(round(e*xf >>> 23)) >>> NLMS_GAIN_FRAC))
  // g is Q(NLMS_GAIN_FRAC), so the gain can exceed 1.0 at low signal levels.
  // Round-to-nearest (ties up) removes the floor-shift negative drift.
  parameter bit NLMS_ENABLE = 1'b0,
  parameter int NLMS_GAIN_FRAC = 19,
  parameter longint NLMS_EPS = 64'd1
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
  output logic y_valid,

  // NLMS control/telemetry (ignored/zero when NLMS_ENABLE=0).
  input  logic [DW-1:0] anc_nlms_mu_q23,
  output logic [DW-1:0] anc_nlms_gain,
  output logic [63:0]   anc_xf_pwr
);

  // ---------------------------
  // Block-RAM memories
  // ---------------------------
  // KR260 port note (see docs/kr260_fxlms_live_anc_port.md): the original
  // zu15mini RTL read these arrays combinationally, same-cycle as the
  // address was computed. A real Xilinx block RAM's read port is
  // *inherently* registered in hardware -- confirmed via isolated
  // synthesis testing that no RTL restructuring can work around that, only
  // adding a real cycle of latency can. Every array below is therefore
  // accessed through the canonical Xilinx true-dual-port template (UG901:
  // `if (we) begin mem[addr]<=din; dout<=din; end else dout<=mem[addr];`,
  // confirmed via isolated synth to be recognized and mapped to real
  // RAMB18E2/RAMB36E2), and every dot-product/update loop in the FSM below
  // has one extra pipeline stage to match. w_ctrl specifically needs two
  // full read+write ports (ANC_UPDATE writes taps idx and idx+1 in the
  // same cycle) -- distributed RAM (LUTRAM) cannot do two writes per cycle
  // at all (a real hardware limit, also confirmed by isolated testing), so
  // block RAM is required there; the other four arrays only ever need a
  // single write per cycle but are kept as block RAM too for consistency
  // and because KR260's XCK26 has ample spare BRAM (only ~3% used).
  (* ram_style = "block" *) logic signed [DW-1:0] u_hist   [0:PATH_LEN-1];
  (* ram_style = "block" *) logic signed [DW-1:0] shat     [0:PATH_LEN-1];
  initial begin
    if (DW != 24 || PATH_LEN < 2 || CTRL_LEN < PATH_LEN || CTRL_LEN % 2)
      $fatal(1,"FxLMS requires Q1.23, PATH_LEN>=2, even CTRL_LEN>=PATH_LEN");
  end
  (* ram_style = "block" *) logic signed [DW-1:0] x_hist   [0:CTRL_LEN-1];
  (* ram_style = "block" *) logic signed [DW-1:0] xf_hist  [0:CTRL_LEN-1];
  (* ram_style = "block" *) logic signed [DW-1:0] w_ctrl   [0:CTRL_LEN-1];

  localparam int PAW = $clog2(PATH_LEN);
  localparam int CAW = $clog2(CTRL_LEN);

  // u_hist: port A (mod_addr-indexed, r/w), port B (idx-indexed, read-only).
  logic ua_we; logic [PAW-1:0] ua_addr; logic signed [DW-1:0] ua_din, ua_dout;
  logic [PAW-1:0] ub_addr; logic signed [DW-1:0] ub_dout;
  always_ff @(posedge clk) begin
    if (ua_we) begin u_hist[ua_addr] <= ua_din; ua_dout <= ua_din; end
    else ua_dout <= u_hist[ua_addr];
  end
  always_ff @(posedge clk) ub_dout <= u_hist[ub_addr];

  // shat: single port (r/w).
  logic sa_we; logic [PAW-1:0] sa_addr; logic signed [DW-1:0] sa_din, sa_dout;
  always_ff @(posedge clk) begin
    if (sa_we) begin shat[sa_addr] <= sa_din; sa_dout <= sa_din; end
    else sa_dout <= shat[sa_addr];
  end

  // x_hist: single port (r/w).
  logic xa_we; logic [CAW-1:0] xa_addr; logic signed [DW-1:0] xa_din, xa_dout;
  always_ff @(posedge clk) begin
    if (xa_we) begin x_hist[xa_addr] <= xa_din; xa_dout <= xa_din; end
    else xa_dout <= x_hist[xa_addr];
  end

  // xf_hist: port A (addr-indexed, r/w), port B (addr_next-indexed, read-only).
  logic fa_we; logic [CAW-1:0] fa_addr; logic signed [DW-1:0] fa_din, fa_dout;
  logic [CAW-1:0] fb_addr; logic signed [DW-1:0] fb_dout;
  always_ff @(posedge clk) begin
    if (fa_we) begin xf_hist[fa_addr] <= fa_din; fa_dout <= fa_din; end
    else fa_dout <= xf_hist[fa_addr];
  end
  always_ff @(posedge clk) fb_dout <= xf_hist[fb_addr];

  // w_ctrl: port A (idx-indexed, r/w), port B (idx+1-indexed, r/w) -- the
  // one array needing two simultaneous writes (ANC_UPDATE).
  logic wa_we; logic [CAW-1:0] wa_addr; logic signed [DW-1:0] wa_din, wa_dout;
  logic wb_we; logic [CAW-1:0] wb_addr; logic signed [DW-1:0] wb_din, wb_dout;
  always_ff @(posedge clk) begin
    if (wa_we) begin w_ctrl[wa_addr] <= wa_din; wa_dout <= wa_din; end
    else wa_dout <= w_ctrl[wa_addr];
  end
  always_ff @(posedge clk) begin
    if (wb_we) begin w_ctrl[wb_addr] <= wb_din; wb_dout <= wb_din; end
    else wb_dout <= w_ctrl[wb_addr];
  end

  // pointers
  logic [PAW-1:0] u_wr_ptr;
  logic [CAW-1:0] x_wr_ptr;
  logic [CAW-1:0] xf_wr_ptr;
  // Address xf_reg was written to, captured the same cycle as xf_reg
  // itself (see the ANC_DOT idx==PATH_LEN+1 write below) so the deferred
  // xf_hist BRAM write one cycle later uses the correct (pre-increment)
  // address instead of racing xf_wr_ptr's own subsequent update.
  logic [CAW-1:0] xf_write_addr;
  // Walking-clear index for CLR_ALL/CLR_ID/CLR_ANC: one address per cycle,
  // not a single-cycle full-array reset -- required for real BRAM
  // inference (a block RAM has no per-word async reset at all). CTRL_LEN
  // is always >= PATH_LEN (enforced by the elaboration-time assertion
  // above), so it's the correct walk bound for CLR_ALL's union of both
  // lengths.
  logic [CAW-1:0] clr_idx;
  logic pending_start_id, pending_start_anc;
  // NLMS state: mu latched at start_anc, exact running xf power, gain.
  logic [DW-1:0] nlms_mu_r;
  logic nlms_on_r, anc_div_done;
  logic signed [DW-1:0] xf_old;
  logic [63:0] xf_pwr_sum;
  logic [DW-1:0] nlms_gain_r;
  wire  nlms_mu_ok = NLMS_ENABLE && (anc_nlms_mu_q23 != '0) && !anc_nlms_mu_q23[DW-1];
  assign anc_nlms_gain = nlms_gain_r;
  assign anc_xf_pwr = xf_pwr_sum;
  localparam longint NLMS_ROUND = 64'sd1 <<< (NLMS_GAIN_FRAC-1);
  initial if (NLMS_ENABLE && (CTRL_LEN < PATH_LEN + 8 || NLMS_GAIN_FRAC < 1 || NLMS_GAIN_FRAC > 23))
    $fatal(1,"NLMS requires CTRL_LEN>=PATH_LEN+8 and 1<=NLMS_GAIN_FRAC<=23");
  // FSM
  typedef enum logic [3:0] {
    IDLE, DONE,
    ID_DIV_WAIT,
    ID_DIV_LATCH,
    ID_DOT, ID_ERR, ID_UPDATE,
    ANC_DOT, ANC_ERR_WAIT, ANC_ERR, ANC_GAIN_WAIT, ANC_UPDATE,
    CLR_ALL, CLR_ID, CLR_ANC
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

  logic [CAW+1:0] idx; // needs headroom up to CTRL_LEN+1 now (see pipeline note below)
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

  // Sub-sequencer shared by ID_UPDATE and ANC_UPDATE (mutually exclusive
  // states): stage 0 is a NEW "request" stage added for the BRAM read
  // latency (present this tap's read address(es)); stages 1/2/3 mirror the
  // original design's stages 0/1/2 (load MAC operands from now-valid
  // registered reads; load the wide gain multiplier; write back), just
  // renumbered.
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



  function automatic int mod_addr(input int base, input int idx_, input int len);
    int tmp;
    begin
      tmp = base - idx_ - 1;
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


   integer addr;
   logic [CAW+1:0] idx_plus1;
   assign idx_plus1 = idx + 1'b1;
   // Clamped tap numbers for address computation: idx can run up to
   // CTRL_LEN+1/PATH_LEN+1 now (pipeline drain cycles) at which point no
   // NEW address needs presenting -- clamp to the last valid tap instead
   // of letting mod_addr() see an out-of-range idx_ (its own wraparound
   // arithmetic is only correct for idx_ < len).
   integer id_dot_tap, anc_dot_tap;

   reg div_start;
   wire div_busy, div_done, div_valid;
   wire [63:0] gain_q23;

   nlms_gain_div_q23 u_gain_div (
      .clk            (clk),
      .rst_n          (rst_n),
      .start          (div_start),
      .mu_q23         (anc_active ? nlms_mu_r : MU_ID_Q23),
      .pwr_q23        (anc_active ? (xf_pwr_sum + 64'(NLMS_EPS)) : pwr_acc),
      .busy           (div_busy),
      .done           (div_done),
      .valid          (div_valid),
      .divide_by_zero (),
      .gain_q23       (gain_q23)
   );

  // ---------------------------
  // BRAM port address/write muxes -- computed combinationally from the
  // current FSM state, one case arm per port. See the port processes
  // above for the actual read/write behavior.
  // ---------------------------
  always_comb begin
    ua_we = 1'b0; ua_addr = '0; ua_din = '0;
    ub_addr = '0;
    sa_we = 1'b0; sa_addr = '0; sa_din = '0;
    xa_we = 1'b0; xa_addr = '0; xa_din = '0;
    fa_we = 1'b0; fa_addr = '0; fa_din = '0;
    fb_addr = '0;
    wa_we = 1'b0; wa_addr = '0; wa_din = '0;
    wb_we = 1'b0; wb_addr = '0; wb_din = '0;

    // External shat coefficient load/readback (only meaningful while idle).
    if (load_shat && idle && shat_load_addr < PATH_LEN) begin
      sa_we = 1'b1; sa_addr = shat_load_addr; sa_din = shat_load_data;
    end

    case (st)
      CLR_ALL: begin
        if (clr_idx < PATH_LEN) begin
          ua_we = 1'b1; ua_addr = clr_idx[PAW-1:0]; ua_din = '0;
          sa_we = 1'b1; sa_addr = clr_idx[PAW-1:0]; sa_din = '0;
        end
        xa_we = 1'b1; xa_addr = clr_idx; xa_din = '0;
        fa_we = 1'b1; fa_addr = clr_idx; fa_din = '0;
        wa_we = 1'b1; wa_addr = clr_idx; wa_din = '0;
      end
      CLR_ID: begin
        ua_we = 1'b1; ua_addr = clr_idx[PAW-1:0]; ua_din = '0;
        sa_we = 1'b1; sa_addr = clr_idx[PAW-1:0]; sa_din = '0;
      end
      CLR_ANC: begin
        xa_we = 1'b1; xa_addr = clr_idx; xa_din = '0;
        fa_we = 1'b1; fa_addr = clr_idx; fa_din = '0;
        wa_we = 1'b1; wa_addr = clr_idx; wa_din = '0;
      end
      IDLE: begin
        if (sample_tick && !start_id && !start_anc) begin
          if (!anc_active) begin
            ua_we = 1'b1; ua_addr = u_wr_ptr; ua_din = probe_in;
          end else begin
            xa_we = 1'b1; xa_addr = x_wr_ptr; xa_din = x_in;
          end
        end
      end
      ID_DOT: begin
        // Present tap id_dot_tap's read addresses while there are still
        // fresh taps to request; hold at the last one otherwise (its
        // result is simply never consumed once idx has moved past it).
        id_dot_tap = (idx < PATH_LEN) ? int'(idx) : (PATH_LEN - 1);
        addr = mod_addr(u_wr_ptr, id_dot_tap, PATH_LEN);
        ua_addr = addr[PAW-1:0];
        sa_addr = id_dot_tap[PAW-1:0];
        ub_addr = id_dot_tap[PAW-1:0];
      end
      ID_UPDATE: begin
        // shat's read address stays at idx for the whole 4-stage sequence
        // (its dout must still be valid, unwritten, at the final write
        // stage); u_hist's only needs to be presented once, at stage 0.
        sa_addr = idx[PAW-1:0];
        addr = mod_addr(u_wr_ptr, idx, PATH_LEN);
        ua_addr = addr[PAW-1:0];
        if (upd_stage == 2'd3) begin
          sa_we = 1'b1; sa_addr = idx[PAW-1:0];
          sa_din = satcoef($signed(sa_dout) + ((gain_mul_raw + 64'sd4194304) >>> 23));
        end
      end
      ANC_DOT: begin
        // NLMS: read the xf_hist entry about to be overwritten (oldest).
        if (nlms_on_r && idx <= 2) fa_addr = xf_wr_ptr;
        anc_dot_tap = (idx < CTRL_LEN) ? int'(idx) : (CTRL_LEN - 1);
        xa_addr = mod_addr(x_wr_ptr, anc_dot_tap, CTRL_LEN);
        wa_addr = (idx < CTRL_LEN) ? idx[CAW-1:0] : (CTRL_LEN - 1);
        sa_addr = (idx < PATH_LEN) ? idx[PAW-1:0] : (PATH_LEN - 1);
        // xf_hist write: this always_comb process is a SEPARATE block from
        // the main sequential FSM below, and re-evaluates the instant any
        // of its inputs (idx, acc_xf, xf_term, xf_wr_ptr -- all updated via
        // NBA in that same sequential block) changes. Recomputing
        // sat24(acc_xf+xf_term) here at idx==PATH_LEN+1 therefore reads
        // idx/acc_xf/xf_term's NEW (just-updated) values one full cycle
        // earlier than the sequential block's OWN "xf_reg<=sat24(acc_xf+
        // xf_term)" (whose blocking-read semantics inside that always_ff
        // use idx's OLD/pre-edge value for the same idx==PATH_LEN+1 check)
        // -- silently dropping the final tap's contribution from what
        // actually lands in the xf_hist BRAM, even though xf_reg itself
        // ends up correct. Only becomes numerically visible once xf
        // magnitudes are large enough to cross a saturating-rounding
        // boundary (first observed ~sample 810 of the Phase 4 vectors).
        // Fixed by using xf_reg/xf_write_addr directly -- both settled,
        // correct registers by the time this fires one cycle later.
        if (idx == PATH_LEN + 2) begin
          fa_we = 1'b1; fa_addr = xf_write_addr; fa_din = xf_reg;
        end
      end
      ANC_UPDATE: begin
        // w_ctrl's two read addresses stay at idx/idx+1 for the whole
        // 4-stage sequence, same reasoning as ID_UPDATE's shat address.
        wa_addr = idx[CAW-1:0];
        wb_addr = idx_plus1[CAW-1:0];
        fa_addr = mod_addr(xf_wr_ptr, idx, CTRL_LEN);
        fb_addr = mod_addr(xf_wr_ptr, idx + 1, CTRL_LEN);
        if (upd_stage == 2'd3) begin
          wa_we = 1'b1; wa_addr = idx[CAW-1:0];
          wa_din = nlms_on_r ? satcoef($signed(wa_dout) + sat24((mac0_raw + NLMS_ROUND) >>> NLMS_GAIN_FRAC))
                             : satcoef($signed(wa_dout) + sat24(mac0_raw >>> 23));
          wb_we = 1'b1; wb_addr = idx_plus1[CAW-1:0];
          wb_din = nlms_on_r ? satcoef($signed(wb_dout) + sat24((mac1_raw + NLMS_ROUND) >>> NLMS_GAIN_FRAC))
                             : satcoef($signed(wb_dout) + sat24(mac1_raw >>> 23));
        end
      end
      default: ;
    endcase
  end

  // ---------------------------
  // main FSM
  // ---------------------------
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      st <= CLR_ALL;
      u_wr_ptr <= 0;
      x_wr_ptr <= 0;
      xf_wr_ptr <= 0;
      xf_write_addr <= 0;
	      y_valid <= 0;
	      id_done <= 0;
	      anc_active <= 0;
	      div_start <= 1'b0;
	      upd_stage <= 2'd0;
      clr_idx <= 0;
      pending_start_id <= 1'b0;
      pending_start_anc <= 1'b0;
      nlms_mu_r <= '0; nlms_on_r <= 1'b0; anc_div_done <= 1'b0;
      xf_old <= '0; xf_pwr_sum <= '0; nlms_gain_r <= '0;

    end else begin
      y_valid <= 0;
      id_done <= 0;

      case (st)

      // ========================
      IDLE: begin
        if (start_id) begin
          anc_active <= 0;
          nlms_on_r <= 1'b0;
          u_wr_ptr <= 0;
          clr_idx <= 0;
          st <= CLR_ID;
        end
        else if (start_anc) begin
          anc_active <= 1;
          // Preserve learned shat; establish a fresh ANC history epoch.
          x_wr_ptr<=0;xf_wr_ptr<=0;
          nlms_mu_r <= anc_nlms_mu_q23; nlms_on_r <= nlms_mu_ok;
          xf_pwr_sum <= '0; nlms_gain_r <= '0; anc_div_done <= 1'b0;
          clr_idx <= 0;
          st <= CLR_ANC;
        end

        if (sample_tick && !start_id && !start_anc) begin
          if (!anc_active) begin
            // ID mode
            mic_latched <= mic_in;
            pwr_acc <= 64'd1;
            u_wr_ptr <= (u_wr_ptr + 1) % PATH_LEN;

            idx <= 0;
            acc <= 0;
            st <= ID_DOT;
          end else if (anc_active) begin
            // ANC mode
            x_wr_ptr <= (x_wr_ptr + 1) % CTRL_LEN;

            idx <= 0;
            acc_y <= 0;
            acc_xf <= 0;
            st <= ANC_DOT;
          end
        end
      end



      // ========================
      // ID: dot(shat, u_hist). KR260 port: 2-stage pipeline (was 1-stage)
      // -- tap idx's read address is presented while idx<PATH_LEN (see the
      // comb mux above); its BRAM dout is valid one cycle later (idx+1);
      // the shared MAC's registered product is valid one cycle after that
      // (idx+2). Accumulate therefore gates on idx>=2 (was idx>=1), and
      // the loop runs 1 cycle longer (through idx==PATH_LEN+1, was
      // PATH_LEN) to drain the extra stage. PATH_LEN+3 total cycles (one
      // fill, one drain -- was PATH_LEN+1).
      ID_DOT: begin
        mac0_a = sa_dout; mac0_b = ua_dout;
        mac1_a = ub_dout; mac1_b = ub_dout;
        if (idx >= 2) begin
          acc <= acc + (mac0_raw >>> 23);
          pwr_acc <= pwr_acc + (mac1_raw >>> PWR_SHIFT);
        end

        if (idx == PATH_LEN + 1) begin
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
      // one tap per 4 cycles (was 3: KR260 port adds stage 0, a BRAM read
      // request). Stage 0 presents u_hist's read address for this tap
      // (shat's own read address is held at idx continuously by the comb
      // mux, so its dout is already correct going into stage 3's write).
      // Stage 1 loads MAC0 with (eid, u_hist's now-valid dout) -- was
      // stage 0. Stage 2 loads the dedicated wide gain multiplier with
      // (norm_gain_q23, stage-1's registered result >>> 23) -- was stage
      // 1. Stage 3 rounds the final increment to nearest (ties toward
      // +infinity) before saturating the shat write (via the comb mux
      // above, since it needs sa_dout) -- was stage 2.
      ID_UPDATE: begin
        case (upd_stage)
          2'd0: begin
            upd_stage <= 2'd1;
          end
          2'd1: begin
            mac0_a = eid;
            mac0_b = ua_dout;
            upd_stage <= 2'd2;
          end
          2'd2: begin
            gain_mul_a = norm_gain_q23;
            gain_mul_b = (mac0_raw >>> 23);
            upd_stage <= 2'd3;
          end
          2'd3: begin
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
      // ANC: compute y = dot(w, x) and xf = dot(shat, x) in one pass.
      // KR260 port: 2-stage pipeline per tap (was 1-stage), same reasoning
      // as ID_DOT -- accumulate gates on idx>=2 (was idx>=1), xf_hist's
      // write and the final y/termination check both shift by the same +1
      // (idx==PATH_LEN+1 and idx==CTRL_LEN+1, were PATH_LEN and CTRL_LEN).
      ANC_DOT: begin
        mac0_a = wa_dout; mac0_b = xa_dout;
        mac1_a = sa_dout; mac1_b = xa_dout;
        // NLMS: MAC1 is free after the xf dot (idx > PATH_LEN+1). Square the
        // new xf and the outgoing oldest xf, then start the gain division.
        if (nlms_on_r) begin
          if (idx == 2) xf_old <= fa_dout;
          if (idx == PATH_LEN + 2) begin mac1_a = xf_reg; mac1_b = xf_reg; end
          if (idx == PATH_LEN + 3) begin
            mac1_a = xf_old; mac1_b = xf_old;
            xf_pwr_sum <= xf_pwr_sum + 64'(sat24(mac1_raw >>> 23));
          end
          if (idx == PATH_LEN + 4) xf_pwr_sum <= xf_pwr_sum - 64'(sat24(mac1_raw >>> 23));
          if (idx == PATH_LEN + 5) begin div_start <= 1'b1; anc_div_done <= 1'b0; end
          if (idx == PATH_LEN + 6) div_start <= 1'b0;
        end

        y_term  = (idx >= 2) ? $signed(sat24(mac0_raw >>> 23)) : 64'sd0;
        xf_term = (idx >= 2 && idx <= PATH_LEN + 1) ? $signed(sat24(mac1_raw >>> 23)) : 64'sd0;
        acc_y  <= acc_y  + y_term;
        acc_xf <= acc_xf + xf_term;

        if (idx == PATH_LEN + 1) begin
          xf_reg <= sat24(acc_xf + xf_term);
          xf_write_addr <= xf_wr_ptr;
          xf_wr_ptr <= (xf_wr_ptr + 1) % CTRL_LEN;
        end

        if (idx == CTRL_LEN + 1) begin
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
        st <= nlms_on_r ? ANC_GAIN_WAIT : ANC_UPDATE;
      end

      // NLMS: wait for the (normally already finished) gain division.
      // gain_q23 = floor((mu<<23)/max(P,1024)); convert to Q(NLMS_GAIN_FRAC).
      ANC_GAIN_WAIT: begin
        if (anc_div_done) begin
          nlms_gain_r <= ((gain_q23 >> (23 - NLMS_GAIN_FRAC)) > 64'd8388607) ? 24'd8388607
                         : 24'(gain_q23 >> (23 - NLMS_GAIN_FRAC));
          st <= ANC_UPDATE;
        end
      end

      // ========================
      // ANC_UPDATE: w_ctrl[k] += MU_ANC_Q23 * (e_reg * xf_hist[addr]) for
      // every tap 0..CTRL_LEN-1 uniformly. Two taps per 4-cycle stage (was
      // 3: KR260 port adds stage 0, a BRAM read request for xf_hist's two
      // addresses -- w_ctrl's own two read addresses are held at idx/
      // idx+1 continuously by the comb mux). Stage 1 computes+saturates
      // err*xf for both taps (MAC0/MAC1, using xf_hist's now-valid douts)
      // -- was stage 0. Stage 2 computes+saturates MU_ANC*stage-1 for both
      // taps, reusing the same lanes -- was stage 1. Stage 3 writes both
      // w_ctrl entries via the comb mux (needs wa_dout/wb_dout) -- was
      // stage 2.
      ANC_UPDATE: begin
        case (upd_stage)
          2'd0: begin
            upd_stage <= 2'd1;
          end
          2'd1: begin
            mac0_a = e_reg; mac0_b = fa_dout;
            mac1_a = e_reg; mac1_b = fb_dout;
            upd_stage <= 2'd2;
          end
          2'd2: begin
            if (nlms_on_r) begin
              mac0_a = nlms_gain_r; mac0_b = sat24((mac0_raw + 64'sd4194304) >>> 23);
              mac1_a = nlms_gain_r; mac1_b = sat24((mac1_raw + 64'sd4194304) >>> 23);
            end else begin
              mac0_a = MU_ANC_Q23; mac0_b = sat24(mac0_raw >>> 23);
              mac1_a = MU_ANC_Q23; mac1_b = sat24(mac1_raw >>> 23);
            end
            upd_stage <= 2'd3;
          end
          2'd3: begin
            if (idx == CTRL_LEN-2) begin
              st <= DONE;
            end else begin
              idx <= idx + 2;
              upd_stage <= 2'd0;
            end
          end
        endcase
      end

      // Walking clears: one address per cycle (not a single-cycle
      // full-array assignment) so u_hist/shat/x_hist/xf_hist/w_ctrl can
      // synthesize as real BRAM (a block RAM has no per-word async reset
      // at all). `idle` is false throughout (st != IDLE), matching the
      // original instant-clear's contract that a caller must wait for
      // `idle` before assuming a fresh start_id/start_anc session is ready
      // -- fxlms_live_stream.sv already only advances once core_idle is
      // observed, so this costs it nothing beyond the extra (PATH_LEN or
      // CTRL_LEN) cycles (tens of microseconds at pl_clk, negligible next
      // to a ~41.6us audio sample period).
      CLR_ALL: begin
        // A caller (or a raw testbench with no idle-wait discipline of its
        // own) might assert start_id/start_anc immediately after reset,
        // before this walking clear has had a chance to finish -- latch
        // it sticky and honor it the instant CLR_ALL completes, rather
        // than silently dropping it the way an un-consumed one-cycle pulse
        // normally would be everywhere else in this FSM.
        if (start_id)  pending_start_id  <= 1'b1;
        if (start_anc) pending_start_anc <= 1'b1;
        if (clr_idx == CTRL_LEN-1) begin
          clr_idx <= 0;
          if (start_id || pending_start_id) begin
            anc_active <= 0; u_wr_ptr <= 0; pending_start_id <= 0; st <= CLR_ID;
          end else if (start_anc || pending_start_anc) begin
            anc_active <= 1; x_wr_ptr <= 0; xf_wr_ptr <= 0; pending_start_anc <= 0; st <= CLR_ANC;
            nlms_mu_r <= anc_nlms_mu_q23; nlms_on_r <= nlms_mu_ok;
            xf_pwr_sum <= '0; nlms_gain_r <= '0; anc_div_done <= 1'b0;
          end else begin
            st <= IDLE;
          end
        end else clr_idx <= clr_idx + 1;
      end

      CLR_ID: begin
        if (clr_idx == PATH_LEN-1) begin
          clr_idx <= 0;
          st <= IDLE;
        end else clr_idx <= clr_idx + 1;
      end

      CLR_ANC: begin
        if (clr_idx == CTRL_LEN-1) begin
          clr_idx <= 0;
          st <= IDLE;
        end else clr_idx <= clr_idx + 1;
      end

      endcase

      // Register this cycle's shared-MAC products, using whatever
      // mac{0,1}_a/b / gain_mul_a/b the case statement above just set
      // (states that don't use a given lane simply leave its operands
      // holding their previous value -- harmless, since nothing reads a
      // lane's registered product outside the states that loaded it).
      if (anc_active && div_valid) anc_div_done <= 1'b1;
      mac0_raw     <= mac0_a * mac0_b;
      mac1_raw     <= mac1_a * mac1_b;
      gain_mul_raw <= gain_mul_a * gain_mul_b;
    end
  end

endmodule
