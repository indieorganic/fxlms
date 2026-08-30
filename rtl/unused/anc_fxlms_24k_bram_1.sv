module anc_fxlms_24k_bram #(
  parameter int DW = 24,
  parameter int Q  = 23,
  parameter int PATH_LEN = 750,
  parameter int CTRL_LEN = 1050,
  parameter int MU_ID_Q23  = 24'sd838861,
  parameter int MU_ANC_Q23 = 24'sd280
)(
  input  logic clk,
  input  logic rst_n,
  input  logic sample_tick,

  input  logic start_id,
  input  logic start_anc,
  output logic id_done,
  output logic anc_active,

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

  integer i;

  initial begin
    for(i=0; i<PATH_LEN; i=i+1) begin
       u_hist[i] = '0;
       shat[i] = '0;
    end 
  end

  // pointers
  logic [$clog2(PATH_LEN)-1:0] u_wr_ptr;
  logic [$clog2(CTRL_LEN)-1:0] x_wr_ptr;

  // FSM
  typedef enum logic [3:0] {
    IDLE,
    ID_DOT, ID_PWR, ID_UPDATE,
    ANC_Y, ANC_XF, ANC_UPDATE
  } st_t;

  st_t st;

  logic [$clog2(CTRL_LEN):0] idx;
  logic signed [63:0] acc;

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
    //tmp = base - idx;
    //if (tmp < 0) tmp = tmp + len;
    tmp = idx;
    return tmp;
  endfunction

  // ---------------------------
  // main FSM
  // ---------------------------
  
  
  q23_t e_dot_h, mu_dot_eh;
  
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      st <= IDLE;
      u_wr_ptr <= 0;
      x_wr_ptr <= 0;
      y_valid <= 0;
      id_done <= 0;
      anc_active <= 0;
    end else begin
      y_valid <= 0;

      case (st)

      // ========================
      IDLE: begin
        if (start_id) begin
          anc_active <= 0;
        end
        if (start_anc) begin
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
          end else begin
            // ANC mode
            x_hist[x_wr_ptr] <= x_in;
            x_wr_ptr <= (x_wr_ptr + 1) % CTRL_LEN;
            e_reg <= err_in;

            idx <= 0;
            acc <= 0;
            st <= ANC_Y;
          end
        end
      end

      // ========================
      // ID: dot(shat, u_hist)
      ID_DOT: begin
        //int addr = idx; //mod_addr(u_wr_ptr, idx, PATH_LEN);
        acc <= acc + mul_q23(shat[idx], u_hist[idx]);

        if (idx == PATH_LEN-1) begin
          zhat <= sat24(acc);
          eid  <= sat24(mic_in - sat24(acc));
          idx  <= 0;
          st   <= ID_UPDATE;
        end else idx++;
      end

      // ========================
      ID_UPDATE: begin
        //int addr = idx; //mod_addr(u_wr_ptr, idx, PATH_LEN);
        
        e_dot_h =  mul_q23(eid, u_hist[idx]);
        mu_dot_eh = mul_q23(MU_ID_Q23, u_hist[idx]);
        
        
        shat[idx] <= sat24(shat[idx] + mu_dot_eh);
       //              mul_q23(MU_ID_Q23,
       //              mul_q23(eid, u_hist[addr])));

        if (idx == PATH_LEN-1) begin
          st <= IDLE;
        end else idx++;
      end

      // ========================
      // ANC: y = dot(w, x)
      ANC_Y: begin
        //int addr = mod_addr(x_wr_ptr, idx, CTRL_LEN);
        acc <= acc + mul_q23(w_ctrl[idx], x_hist[idx]);

        if (idx == CTRL_LEN-1) begin
          y_reg <= sat24(acc);
          idx <= 0;
          acc <= 0;
          st <= ANC_XF;
        end else idx++;
      end

      // ========================
      // ANC: xf = dot(shat, x_hist)
      ANC_XF: begin
        int addr = mod_addr(x_wr_ptr, idx, CTRL_LEN);
        acc <= acc + mul_q23(shat[idx], x_hist[addr]);

        if (idx == PATH_LEN-1) begin
          xf_reg <= sat24(acc);

          // push xf_hist
          for (int i=CTRL_LEN-1;i>0;i--) xf_hist[i] <= xf_hist[i-1];
          xf_hist[0] <= sat24(acc);

          idx <= 0;
          st <= ANC_UPDATE;
        end else idx++;
      end

      // ========================
      ANC_UPDATE: begin
        w_ctrl[idx] <= sat24(
          w_ctrl[idx] +
          mul_q23(MU_ANC_Q23,
          mul_q23(e_reg, xf_hist[idx]))
        );

        if (idx == CTRL_LEN-1) begin
          y_out   <= y_reg;
          y_valid <= 1;
          st <= IDLE;
        end else idx++;
      end

      endcase
    end
  end

endmodule

