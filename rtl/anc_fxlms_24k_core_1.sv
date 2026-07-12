module anc_fxlms_24k_core #(
  parameter int Q          = 23,
  parameter int DW         = 24,
  parameter int PATH_LEN   = 750,
  parameter int CTRL_LEN   = 1050,
  parameter int MU_ID_Q23  = 24'sd838861,
  parameter int MU_ANC_Q23 = 24'sd280,
  parameter int NS_ID      = 36000,
  parameter int EPSILON  = 64'd1,
  parameter int PWR_SHIFT = 23
)(
  input  logic                  clk,
  input  logic                  rst_n,
  input  logic                  sample_tick,

  input  logic                  start_id,
  input  logic                  start_anc,
  output logic                  id_done,
  output logic                  anc_active,
  output logic [1:0]            mode,

  input  logic signed [DW-1:0]  probe_in,
  input  logic signed [DW-1:0]  mic_in,

  input  logic signed [DW-1:0]  x_in,
  input  logic signed [DW-1:0]  err_in,

  output logic signed [DW-1:0]  y_out,
  output logic                  y_out_valid,

  output logic                  busy,
  output logic [15:0]           sample_count,
  output logic signed [DW-1:0]  dbg_zhat,
  output logic signed [DW-1:0]  dbg_xf,
  output logic signed [DW-1:0]  dbg_e,
  output logic signed [DW-1:0]  dbg_gain,

  input  logic                  coef_rd_en,
  input  logic [10:0]           coef_rd_addr,
  input  logic                  coef_rd_sel,
  output logic signed [DW-1:0]  coef_rd_data
);

  typedef enum logic [3:0] {
    ST_IDLE,
    ST_ID_DOT,
    ST_ID_ERR,
    ST_ID_PWR,
//   ST_ID_GAIN,
    ST_ID_UPDATE,
    ST_DONE,
    ST_ANC_Y_DOT,
    ST_ANC_XF_DOT,
    ST_ANC_UPDATE,
    ST_OUTPUT
  } state_t;

  state_t st;

  logic signed [DW-1:0] u_hist   [0:PATH_LEN-1];
  logic signed [DW-1:0] x_hist   [0:CTRL_LEN-1];
  logic signed [DW-1:0] xf_hist  [0:CTRL_LEN-1];
  logic signed [DW-1:0] shat     [0:PATH_LEN-1];
  logic signed [DW-1:0] w_ctrl   [0:CTRL_LEN-1];

  logic signed [DW-1:0] zhat_reg, eid_reg, gain_id_reg;
  logic signed [DW-1:0] y_reg, xf_reg, e_reg;

  logic [10:0] idx;
  logic [15:0] id_sample_cnt;

  logic signed [63:0] acc;
  logic signed [63:0] pwr_acc;
  logic signed [63:0] tmp64;

  logic signed [63:0] prod_full;
  logic signed [63:0] prod_q23;

  logic signed [63:0] pwr_next;
  logic signed [63:0] upd_term;
  logic signed [63:0] norm_gain_q23;
  
  integer i;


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



  function automatic q23_t mul_q23 (input q23_t a, input q23_t b);
    logic signed [47:0] mult;
    logic signed [63:0] shifted;
    begin
      mult    = a * b;
      shifted = $signed(mult) >>> FRAC_W;
      mul_q23 = sat24(shifted);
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




  always_comb begin
    if (coef_rd_en) begin
      coef_rd_data = coef_rd_sel ? w_ctrl[coef_rd_addr] : shat[coef_rd_addr];
    end else begin
      coef_rd_data = '0;
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      st           <= ST_IDLE;
      mode         <= 2'd0;
      id_done      <= 1'b0;
      anc_active   <= 1'b0;
      busy         <= 1'b0;
      y_out        <= '0;
      y_out_valid  <= 1'b0;
      sample_count <= '0;
      id_sample_cnt<= '0;
      idx          <= '0;
      acc          <= '0;
      pwr_acc      <= 64'd1;
      zhat_reg     <= '0;
      eid_reg      <= '0;
      gain_id_reg  <= '0;
      y_reg        <= '0;
      xf_reg       <= '0;
      e_reg        <= '0;
      dbg_zhat     <= '0;
      dbg_xf       <= '0;
      dbg_e        <= '0;
      dbg_gain     <= '0;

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
      y_out_valid <= 1'b0;

      case (st)
        ST_IDLE: begin
          busy <= 1'b0;

          if (start_id) begin
            mode       <= 2'd1;
            anc_active <= 1'b0;
            id_done    <= 1'b0;
          end else if (start_anc) begin
            mode       <= 2'd2;
            anc_active <= 1'b1;
          end

          if (sample_tick && mode == 2'd1) begin
            busy <= 1'b1;

            for (i=PATH_LEN-1; i>0; i--) u_hist[i] <= u_hist[i-1];
            u_hist[0] <= probe_in;

            idx <= 0;
            acc <= 0;
            st  <= ST_ID_DOT;
          end else if (sample_tick && mode == 2'd2) begin
            busy <= 1'b1;

            for (i=CTRL_LEN-1; i>0; i--) x_hist[i] <= x_hist[i-1];
            x_hist[0] <= x_in;
            e_reg <= err_in;

            idx <= 0;
            acc <= 0;
            st  <= ST_ANC_Y_DOT;
          end
        end

        // -------- ID mode --------
        ST_ID_DOT: begin
          //acc <= acc + $signed(mul_q23(shat[idx], u_hist[idx]));
          
          prod_full = $signed(shat[idx]) * $signed(u_hist[idx]);
          prod_q23  = (prod_full >>> 23);
          acc   <= acc + prod_q23;
          
          if (idx == PATH_LEN-1) begin
            //zhat_reg <= sat24(acc + $signed(mul_q23(shat[idx], u_hist[idx])));
            //dbg_zhat <= sat24(acc + $signed(mul_q23(shat[idx], u_hist[idx])));
            //eid_reg  <= sat24($signed(mic_in) - $signed(sat24(acc + $signed(mul_q23(shat[idx], u_hist[idx])))));
            //dbg_e    <= sat24($signed(mic_in) - $signed(sat24(acc + $signed(mul_q23(shat[idx], u_hist[idx])))));
            //idx      <= 0;
            //pwr_acc  <= 64'd1;
            //st       <= ST_ID_PWR;
            st <= ST_ID_ERR;
          end else begin
            idx <= idx + 1;
          end
        end

        ST_ID_ERR: begin
          zhat_reg <= sat24(acc);
          dbg_zhat <=  sat24(acc);
          eid_reg  <= sat24($signed(mic_in) - $signed(sat24(acc)));
          dbg_e    <= sat24($signed(mic_in) - $signed(sat24(acc)));
          idx     <= '0;
          pwr_acc <= EPSILON;
          st   <= ST_ID_PWR;
        end

/**
        ST_ID_PWR: begin
          pwr_acc <= pwr_acc + $signed(mul_q23(u_hist[idx], u_hist[idx]));
          if (idx == PATH_LEN-1) begin
            st  <= ST_ID_GAIN;
          end else begin
            idx <= idx + 1;
          end
        end
**/
        ST_ID_PWR: begin
          prod_full = $signed(u_hist[idx]) * $signed(u_hist[idx]);
          prod_q23  = (prod_full >>> PWR_SHIFT);
          pwr_next  = pwr_acc + prod_q23;
          pwr_acc   <= pwr_next;
          if (idx == PATH_LEN-1) begin
            if (pwr_next != 0)
              norm_gain_q23 <= ($signed(MU_ID_Q23) <<< 23) / $signed(pwr_next);
            else
              norm_gain_q23 <= '0;
            idx   <= '0;
            st <= ST_ID_UPDATE;;
          end else begin
            idx <= idx + 1'b1;
          end
        end

        ST_ID_UPDATE: begin
          prod_full = $signed(eid_reg) * $signed(u_hist[idx]);
          prod_q23  = (prod_full >>> 23);
          upd_term  = ($signed(norm_gain_q23) * $signed(prod_q23)) >>> 23;
          shat[idx] <= satcoef($signed(shat[idx]) + upd_term);
          if (idx == PATH_LEN-1) begin
            id_sample_cnt <= id_sample_cnt + 1;
            sample_count  <= sample_count + 1;
            if (id_sample_cnt == NS_ID-1) begin
              id_done <= 1'b1;
              mode    <= 2'd0;
            end
            st <= ST_DONE;
          end else begin
            idx <= idx + 1;
          end
        end
        ST_DONE: begin
          //sample_done <= 1'b1;
          st <= ST_IDLE;
        end

/***
        ST_ID_GAIN: begin
          if (pwr_acc != 0)
            gain_id_reg <= sat24(($signed(MU_ID_Q23) <<< Q) / pwr_acc);
          else
            gain_id_reg <= '0;

          dbg_gain <= gain_id_reg;
          idx <= 0;
          st  <= ST_ID_UPDATE;
        end

        ST_ID_UPDATE: begin
          shat[idx] <= sat24($signed(shat[idx]) + $signed(mul_q23(gain_id_reg, mul_q23(eid_reg, u_hist[idx]))));
          if (idx == PATH_LEN-1) begin
            id_sample_cnt <= id_sample_cnt + 1;
            sample_count  <= sample_count + 1;
            if (id_sample_cnt == NS_ID-1) begin
              id_done <= 1'b1;
              mode    <= 2'd0;
            end
            st <= ST_IDLE;
          end else begin
            idx <= idx + 1;
          end
        end
**/

        // -------- ANC mode --------
        ST_ANC_Y_DOT: begin
          acc <= acc + $signed(mul_q23(w_ctrl[idx], x_hist[idx]));
          if (idx == CTRL_LEN-1) begin
            y_reg <= sat24(acc + $signed(mul_q23(w_ctrl[idx], x_hist[idx])));
            idx   <= 0;
            acc   <= 0;
            st    <= ST_ANC_XF_DOT;
          end else begin
            idx <= idx + 1;
          end
        end

        ST_ANC_XF_DOT: begin
          acc <= acc + $signed(mul_q23(shat[idx], x_hist[idx]));
          if (idx == PATH_LEN-1) begin
            xf_reg  <= sat24(acc + $signed(mul_q23(shat[idx], x_hist[idx])));
            dbg_xf  <= sat24(acc + $signed(mul_q23(shat[idx], x_hist[idx])));

            for (i=CTRL_LEN-1; i>0; i--) xf_hist[i] <= xf_hist[i-1];
            xf_hist[0] <= sat24(acc + $signed(mul_q23(shat[idx], x_hist[idx])));

            idx <= 0;
            st  <= ST_ANC_UPDATE;
          end else begin
            idx <= idx + 1;
          end
        end

        ST_ANC_UPDATE: begin
          w_ctrl[idx] <= sat24($signed(w_ctrl[idx]) + $signed(mul_q23(MU_ANC_Q23, mul_q23(e_reg, xf_hist[idx]))));
          if (idx == CTRL_LEN-1) begin
            y_out       <= y_reg;
            y_out_valid <= 1'b1;
            dbg_e       <= e_reg;
            sample_count<= sample_count + 1;
            st          <= ST_DONE;
          end else begin
            idx <= idx + 1;
          end
        end

        default: st <= ST_IDLE;
      endcase
    end
  end
endmodule

