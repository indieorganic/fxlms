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
  output logic id_done,
  output logic anc_active,
  output logic idle,

  input  logic signed [DW-1:0] probe_in,
  input  logic signed [DW-1:0] mic_in,

  input  logic signed [DW-1:0] x_in,
  input  logic signed [DW-1:0] err_in,

  output logic signed [DW-1:0] y_out,
  output logic y_valid
);

  // ---------------------------
  // BRAM memories
  // ---------------------------
  logic signed [DW-1:0] u_hist   [0:PATH_LEN-1];
  logic signed [DW-1:0] shat     [0:PATH_LEN-1];
  logic signed [DW-1:0] x_hist   [0:CTRL_LEN-1];
  logic signed [DW-1:0] xf_hist  [0:CTRL_LEN-1];
  logic signed [DW-1:0] w_ctrl   [0:CTRL_LEN-1];

  // pointers
  logic [$clog2(PATH_LEN)-1:0] u_wr_ptr;
  logic [$clog2(CTRL_LEN)-1:0] x_wr_ptr;
  logic [$clog2(CTRL_LEN)-1:0] xf_wr_ptr;
  // FSM
  typedef enum logic [3:0] {
    IDLE, DONE,ID_PWR,
    ID_DIV_WAIT,
    ID_DIV_LATCH,
    ID_DOT, ID_ERR, ID_UPDATE,
    ANC_DOT, ANC_ERR, ANC_UPDATE
  } st_t;

  st_t st;

  // A caller must not assert sample_tick while the core is busy: sample_tick
  // is only consumed in the IDLE state, so a tick that arrives mid-sample is
  // silently dropped and the core stalls waiting for another one that never
  // comes. Expose the true busy/idle status so a streaming wrapper can gate
  // its own readiness on it instead of inferring completion from y_valid,
  // which pulses once y_out is ready but well before the coefficient-update
  // phase (ANC_ERR/ANC_UPDATE, or ID_ERR..ID_UPDATE) finishes and the core
  // actually returns to IDLE.
  assign idle = (st == IDLE);

  logic [$clog2(CTRL_LEN):0] idx;
  logic signed [63:0] acc;
  logic signed [63:0] acc_y;
  logic signed [63:0] acc_xf;

  logic signed [63:0] pwr_acc;
  logic signed [63:0] tmp64;

  logic signed [63:0] prod_full;
  logic signed [63:0] prod_q23;

  logic signed [63:0] pwr_next;
  logic signed [63:0] upd_term;
  logic signed [63:0] norm_gain_q23;
  logic signed [63:0] dot_y_terms;
  logic signed [63:0] dot_xf_terms;
  



  logic signed [DW-1:0] zhat, eid;
  logic signed [DW-1:0] y_reg, xf_reg;
  logic signed [DW-1:0] e_reg;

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

      if (load_shat) begin
        shat[shat_load_addr] <= shat_load_data;
      end

      case (st)

      // ========================
      IDLE: begin
        if (start_id) begin
          anc_active <= 0;
        end        
        else if (start_anc) begin
          anc_active <= 1;
        end

        if (sample_tick) begin
          if (!anc_active) begin
            // ID mode
            u_hist[u_wr_ptr] <= probe_in;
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
      // ID: dot(shat, u_hist)
      ID_DOT: begin
        addr = mod_addr(u_wr_ptr, idx, PATH_LEN);
        
        prod_full = $signed(shat[idx]) * $signed(u_hist[addr]);
        prod_q23  = (prod_full >>> 23);
        acc   <= acc + prod_q23;
 
        if (idx == PATH_LEN-1) begin
          idx  <= 0;
          st <= ID_ERR;
        end else idx++;
      end

      ID_ERR: begin
          zhat <= sat24(acc);
          eid  <= sat24(mic_in - sat24(acc)); 
          pwr_acc <= 64'd1; //EPSILON;
          st   <= ID_PWR;
          //norm_gain_q23 <= $signed(MU_ID_Q23);             
      end

      ID_PWR: begin
          prod_full = $signed(u_hist[idx]) * $signed(u_hist[idx]);
          prod_q23  = (prod_full >>> PWR_SHIFT);
          pwr_next  = pwr_acc + prod_q23;
          pwr_acc   <= pwr_next;
          if (idx == PATH_LEN-1) begin
            if (pwr_next != 0) begin
              //norm_gain_q23 <= ($signed(MU_ID_Q23) <<< 23) / $signed(pwr_next);
              div_start <= 1'b1;
              st   <= ID_DIV_WAIT;
            end  
            else begin
              norm_gain_q23 <= '0;
              st <= ID_UPDATE;
            end
            idx   <= '0;            
          end else begin
            idx <= idx + 1'b1;
          end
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
          st <= ID_UPDATE;
      end


      // ========================
      ID_UPDATE: begin

          addr = mod_addr(u_wr_ptr, idx, PATH_LEN);
          prod_full = $signed(eid) * $signed(u_hist[addr]);
          prod_q23  = (prod_full >>> 23);
          upd_term  = ($signed(norm_gain_q23) * $signed(prod_q23)) >>> 23;
          shat[idx] <= satcoef($signed(shat[idx]) + upd_term);
          if (idx == PATH_LEN-1) begin
            st <= DONE;
          end else begin
            idx <= idx + 1;
          end
     
     
      end

      DONE: begin
          st <= IDLE;
      end  

      // ========================
      // ANC: compute y = dot(w, x) and xf = dot(shat, x) in one pass.
      ANC_DOT: begin
        addr = mod_addr(x_wr_ptr, idx, CTRL_LEN);
        addr_next = mod_addr(x_wr_ptr, idx + 1, CTRL_LEN);

        dot_y_terms = $signed(mul_q23(w_ctrl[idx], x_hist[addr])) +
                      $signed(mul_q23(w_ctrl[idx + 1], x_hist[addr_next]));

        dot_xf_terms = 0;
        if (idx < PATH_LEN)
          dot_xf_terms = dot_xf_terms + $signed(mul_q23(shat[idx], x_hist[addr]));
        if (idx + 1 < PATH_LEN)
          dot_xf_terms = dot_xf_terms + $signed(mul_q23(shat[idx + 1], x_hist[addr_next]));

        acc_y <= acc_y + dot_y_terms;
        acc_xf <= acc_xf + dot_xf_terms;

        if (idx == PATH_LEN-2) begin
          xf_reg <= sat24(acc_xf + dot_xf_terms);
          xf_hist[xf_wr_ptr] <= sat24(acc_xf + dot_xf_terms);
          xf_wr_ptr <= (xf_wr_ptr + 1) % CTRL_LEN;
        end

        if (idx == CTRL_LEN-2) begin
          y_reg <= sat24(acc_y + dot_y_terms);
          y_out <= sat24(acc_y + dot_y_terms);
          y_valid <= 1'b1;
          idx <= 0;
          st <= ANC_ERR;
        end else idx <= idx + 2;
      end

      ANC_ERR: begin
        e_reg <= err_in;
        addr = mod_addr(xf_wr_ptr, 0, CTRL_LEN);
        addr_next = mod_addr(xf_wr_ptr, 1, CTRL_LEN);
        w_ctrl[0] <= sat24(
          w_ctrl[0] +
          mul_q23(MU_ANC_Q23,
          mul_q23(err_in, xf_hist[addr]))
        );
        w_ctrl[1] <= sat24(
          w_ctrl[1] +
          mul_q23(MU_ANC_Q23,
          mul_q23(err_in, xf_hist[addr_next]))
        );
        idx <= 2;
        st <= ANC_UPDATE;
      end

      // ========================
      ANC_UPDATE: begin
        addr = mod_addr(xf_wr_ptr, idx, CTRL_LEN);
        addr_next = mod_addr(xf_wr_ptr, idx + 1, CTRL_LEN);
        w_ctrl[idx] <= sat24(
          w_ctrl[idx] +
          mul_q23(MU_ANC_Q23,
          mul_q23(e_reg, xf_hist[addr]))
        );
        w_ctrl[idx + 1] <= sat24(
          w_ctrl[idx + 1] +
          mul_q23(MU_ANC_Q23,
          mul_q23(e_reg, xf_hist[addr_next]))
        );

        if (idx == CTRL_LEN-2) begin
          st <= DONE;
        end else idx <= idx + 2;
      end

      endcase
    end
  end

endmodule
