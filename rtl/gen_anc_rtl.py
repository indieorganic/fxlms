from pathlib import Path
base = Path("/mnt/data/anc_pipe_rtl")
base.mkdir(exist_ok=True)

files = {}

files["simple_sync_fifo.sv"] = r'''
module simple_sync_fifo #(
  parameter integer WIDTH = 64,
  parameter integer DEPTH = 4
)(
  input  wire                 clk,
  input  wire                 rst_n,
  input  wire                 wr_en,
  input  wire [WIDTH-1:0]     wr_data,
  output wire                 full,
  input  wire                 rd_en,
  output wire [WIDTH-1:0]     rd_data,
  output wire                 empty,
  output reg  [31:0]          count
);
  localparam integer AW = (DEPTH <= 2) ? 1 : $clog2(DEPTH);

  reg [WIDTH-1:0] mem [0:DEPTH-1];
  reg [AW-1:0] wr_ptr, rd_ptr;

  assign empty   = (count == 0);
  assign full    = (count == DEPTH);
  assign rd_data = mem[rd_ptr];

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      wr_ptr <= {AW{1'b0}};
      rd_ptr <= {AW{1'b0}};
      count  <= 32'd0;
    end else begin
      case ({wr_en && !full, rd_en && !empty})
        2'b10: begin
          mem[wr_ptr] <= wr_data;
          wr_ptr <= (wr_ptr == DEPTH-1) ? {AW{1'b0}} : (wr_ptr + 1'b1);
          count <= count + 32'd1;
        end
        2'b01: begin
          rd_ptr <= (rd_ptr == DEPTH-1) ? {AW{1'b0}} : (rd_ptr + 1'b1);
          count <= count - 32'd1;
        end
        2'b11: begin
          mem[wr_ptr] <= wr_data;
          wr_ptr <= (wr_ptr == DEPTH-1) ? {AW{1'b0}} : (wr_ptr + 1'b1);
          rd_ptr <= (rd_ptr == DEPTH-1) ? {AW{1'b0}} : (rd_ptr + 1'b1);
        end
        default: ;
      endcase
    end
  end
endmodule
'''

files["udiv64_seq.sv"] = r'''
module udiv64_seq (
  input  wire         clk,
  input  wire         rst_n,
  input  wire         start,
  input  wire [63:0]  dividend,
  input  wire [63:0]  divisor,
  output reg          busy,
  output reg          done,
  output reg          valid,
  output reg          divide_by_zero,
  output reg  [63:0]  quotient,
  output reg  [63:0]  remainder
);
  reg [63:0] divisor_r;
  reg [63:0] quotient_r;
  reg [63:0] dividend_shift;
  reg [64:0] rem_r;
  reg [6:0]  iter;
  reg [64:0] rem_shifted;
  reg [64:0] rem_sub;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      busy           <= 1'b0;
      done           <= 1'b0;
      valid          <= 1'b0;
      divide_by_zero <= 1'b0;
      quotient       <= 64'd0;
      remainder      <= 64'd0;
      divisor_r      <= 64'd0;
      quotient_r     <= 64'd0;
      dividend_shift <= 64'd0;
      rem_r          <= 65'd0;
      iter           <= 7'd0;
      rem_shifted    <= 65'd0;
      rem_sub        <= 65'd0;
    end else begin
      done  <= 1'b0;
      valid <= 1'b0;

      if (start && !busy) begin
        if (divisor == 64'd0) begin
          busy           <= 1'b0;
          done           <= 1'b1;
          valid          <= 1'b0;
          divide_by_zero <= 1'b1;
          quotient       <= 64'd0;
          remainder      <= dividend;
        end else begin
          busy           <= 1'b1;
          divide_by_zero <= 1'b0;
          divisor_r      <= divisor;
          quotient_r     <= 64'd0;
          dividend_shift <= dividend;
          rem_r          <= 65'd0;
          iter           <= 7'd64;
        end
      end else if (busy) begin
        rem_shifted = {rem_r[63:0], dividend_shift[63]};
        rem_sub     = rem_shifted - {1'b0, divisor_r};
        dividend_shift <= {dividend_shift[62:0], 1'b0};

        if (!rem_sub[64]) begin
          rem_r      <= rem_sub;
          quotient_r <= {quotient_r[62:0], 1'b1};
        end else begin
          rem_r      <= rem_shifted;
          quotient_r <= {quotient_r[62:0], 1'b0};
        end

        iter <= iter - 7'd1;

        if (iter == 7'd1) begin
          busy      <= 1'b0;
          done      <= 1'b1;
          valid     <= 1'b1;
          quotient  <= {quotient_r[62:0], !rem_sub[64]};
          remainder <= (!rem_sub[64]) ? rem_sub[63:0] : rem_shifted[63:0];
        end
      end
    end
  end
endmodule
'''

files["anc_stage_ydot.sv"] = r'''
module anc_stage_ydot #(
  parameter integer DW       = 24,
  parameter integer Q        = 23,
  parameter integer CTRL_LEN = 1050
)(
  input  wire                        clk,
  input  wire                        rst_n,

  input  wire                        in_valid,
  output wire                        in_ready,
  input  wire [15:0]                 in_sample_id,
  input  wire [$clog2(CTRL_LEN)-1:0] in_x_wr_ptr,
  input  wire signed [DW-1:0]        in_err,

  output reg                         out_valid,
  input  wire                        out_ready,
  output reg  [15:0]                 out_sample_id,
  output reg  [$clog2(CTRL_LEN)-1:0] out_x_wr_ptr,
  output reg  signed [DW-1:0]        out_err,
  output reg  signed [DW-1:0]        out_y,

  output reg  [$clog2(CTRL_LEN)-1:0] x_rd_addr,
  input  wire signed [DW-1:0]        x_rd_data,
  output reg  [$clog2(CTRL_LEN)-1:0] w_rd_addr,
  input  wire signed [DW-1:0]        w_rd_data,

  output reg                         busy
);
  localparam integer CW = $clog2(CTRL_LEN);

  reg [CW:0] k;
  reg [CW-1:0] wr_ptr_r;
  reg [15:0] sample_id_r;
  reg signed [DW-1:0] err_r;
  reg signed [63:0] acc;

  function automatic signed [DW-1:0] sat24(input signed [63:0] x);
    begin
      if (x > 24'sh7FFFFF)       sat24 = 24'sh7FFFFF;
      else if (x < -24'sh800000) sat24 = -24'sh800000;
      else                       sat24 = x[DW-1:0];
    end
  endfunction

  function automatic [CW-1:0] wrap_sub;
    input [CW-1:0] base;
    input [CW:0] idx_i;
    integer tmp;
    begin
      tmp = base - idx_i;
      while (tmp < 0) tmp = tmp + CTRL_LEN;
      wrap_sub = tmp[CW-1:0];
    end
  endfunction

  assign in_ready = !busy && (!out_valid || out_ready);

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      busy          <= 1'b0;
      out_valid     <= 1'b0;
      out_sample_id <= 16'd0;
      out_x_wr_ptr  <= {CW{1'b0}};
      out_err       <= {DW{1'b0}};
      out_y         <= {DW{1'b0}};
      x_rd_addr     <= {CW{1'b0}};
      w_rd_addr     <= {CW{1'b0}};
      k             <= {(CW+1){1'b0}};
      wr_ptr_r      <= {CW{1'b0}};
      sample_id_r   <= 16'd0;
      err_r         <= {DW{1'b0}};
      acc           <= 64'd0;
    end else begin
      if (out_valid && out_ready)
        out_valid <= 1'b0;

      if (!busy) begin
        if (in_valid && in_ready) begin
          busy        <= 1'b1;
          k           <= {(CW+1){1'b0}};
          acc         <= 64'd0;
          wr_ptr_r    <= in_x_wr_ptr;
          sample_id_r <= in_sample_id;
          err_r       <= in_err;
          x_rd_addr   <= wrap_sub(in_x_wr_ptr, {(CW+1){1'b0}});
          w_rd_addr   <= {CW{1'b0}};
        end
      end else begin
        acc <= acc + $signed(x_rd_data) * $signed(w_rd_data);

        if (k == CTRL_LEN-1) begin
          busy          <= 1'b0;
          out_valid     <= 1'b1;
          out_sample_id <= sample_id_r;
          out_x_wr_ptr  <= wr_ptr_r;
          out_err       <= err_r;
          out_y         <= sat24((acc + $signed(x_rd_data) * $signed(w_rd_data)) >>> Q);
        end else begin
          k         <= k + 1'b1;
          x_rd_addr <= wrap_sub(wr_ptr_r, k + 1'b1);
          w_rd_addr <= k + 1'b1;
        end
      end
    end
  end
endmodule
'''

files["anc_stage_xfdot.sv"] = r'''
module anc_stage_xfdot #(
  parameter integer DW       = 24,
  parameter integer Q        = 23,
  parameter integer PATH_LEN = 750,
  parameter integer CTRL_LEN = 1050
)(
  input  wire                        clk,
  input  wire                        rst_n,

  input  wire                        in_valid,
  output wire                        in_ready,
  input  wire [15:0]                 in_sample_id,
  input  wire [$clog2(CTRL_LEN)-1:0] in_x_wr_ptr,
  input  wire signed [DW-1:0]        in_err,
  input  wire signed [DW-1:0]        in_y,

  output reg                         out_valid,
  input  wire                        out_ready,
  output reg  [15:0]                 out_sample_id,
  output reg  [$clog2(CTRL_LEN)-1:0] out_x_wr_ptr,
  output reg  signed [DW-1:0]        out_err,
  output reg  signed [DW-1:0]        out_y,
  output reg  signed [DW-1:0]        out_xf,

  output reg  [$clog2(CTRL_LEN)-1:0] x_rd_addr,
  input  wire signed [DW-1:0]        x_rd_data,
  output reg  [$clog2(PATH_LEN)-1:0] shat_rd_addr,
  input  wire signed [DW-1:0]        shat_rd_data,

  output reg                         xf_wr_en,
  output reg  [$clog2(CTRL_LEN)-1:0] xf_wr_addr,
  output reg  signed [DW-1:0]        xf_wr_data,

  output reg                         busy
);
  localparam integer CW = $clog2(CTRL_LEN);
  localparam integer PW = $clog2(PATH_LEN);

  reg [PW:0] k;
  reg [CW-1:0] wr_ptr_r;
  reg [15:0] sample_id_r;
  reg signed [DW-1:0] err_r, y_r;
  reg signed [63:0] acc;

  function automatic signed [DW-1:0] sat24(input signed [63:0] x);
    begin
      if (x > 24'sh7FFFFF)       sat24 = 24'sh7FFFFF;
      else if (x < -24'sh800000) sat24 = -24'sh800000;
      else                       sat24 = x[DW-1:0];
    end
  endfunction

  function automatic [CW-1:0] wrap_sub_ctrl;
    input [CW-1:0] base;
    input [PW:0] idx_i;
    integer tmp;
    begin
      tmp = base - idx_i;
      while (tmp < 0) tmp = tmp + CTRL_LEN;
      wrap_sub_ctrl = tmp[CW-1:0];
    end
  endfunction

  assign in_ready = !busy && (!out_valid || out_ready);

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      busy          <= 1'b0;
      out_valid     <= 1'b0;
      out_sample_id <= 16'd0;
      out_x_wr_ptr  <= {CW{1'b0}};
      out_err       <= {DW{1'b0}};
      out_y         <= {DW{1'b0}};
      out_xf        <= {DW{1'b0}};
      x_rd_addr     <= {CW{1'b0}};
      shat_rd_addr  <= {PW{1'b0}};
      xf_wr_en      <= 1'b0;
      xf_wr_addr    <= {CW{1'b0}};
      xf_wr_data    <= {DW{1'b0}};
      k             <= {(PW+1){1'b0}};
      wr_ptr_r      <= {CW{1'b0}};
      sample_id_r   <= 16'd0;
      err_r         <= {DW{1'b0}};
      y_r           <= {DW{1'b0}};
      acc           <= 64'd0;
    end else begin
      xf_wr_en <= 1'b0;
      if (out_valid && out_ready)
        out_valid <= 1'b0;

      if (!busy) begin
        if (in_valid && in_ready) begin
          busy        <= 1'b1;
          k           <= {(PW+1){1'b0}};
          acc         <= 64'd0;
          wr_ptr_r    <= in_x_wr_ptr;
          sample_id_r <= in_sample_id;
          err_r       <= in_err;
          y_r         <= in_y;
          x_rd_addr   <= wrap_sub_ctrl(in_x_wr_ptr, {(PW+1){1'b0}});
          shat_rd_addr<= {PW{1'b0}};
        end
      end else begin
        acc <= acc + $signed(x_rd_data) * $signed(shat_rd_data);

        if (k == PATH_LEN-1) begin
          busy          <= 1'b0;
          out_valid     <= 1'b1;
          out_sample_id <= sample_id_r;
          out_x_wr_ptr  <= wr_ptr_r;
          out_err       <= err_r;
          out_y         <= y_r;
          out_xf        <= sat24((acc + $signed(x_rd_data) * $signed(shat_rd_data)) >>> Q);

          xf_wr_en      <= 1'b1;
          xf_wr_addr    <= wr_ptr_r;
          xf_wr_data    <= sat24((acc + $signed(x_rd_data) * $signed(shat_rd_data)) >>> Q);
        end else begin
          k            <= k + 1'b1;
          x_rd_addr    <= wrap_sub_ctrl(wr_ptr_r, k + 1'b1);
          shat_rd_addr <= k + 1'b1;
        end
      end
    end
  end
endmodule
'''

files["anc_stage_wupd.sv"] = r'''
module anc_stage_wupd #(
  parameter integer DW       = 24,
  parameter integer Q        = 23,
  parameter integer CTRL_LEN = 1050,
  parameter signed [DW-1:0] MU_ANC_Q23 = 24'sd280
)(
  input  wire                        clk,
  input  wire                        rst_n,

  input  wire                        in_valid,
  output wire                        in_ready,
  input  wire [15:0]                 in_sample_id,
  input  wire [$clog2(CTRL_LEN)-1:0] in_x_wr_ptr,
  input  wire signed [DW-1:0]        in_err,
  input  wire signed [DW-1:0]        in_y,
  input  wire signed [DW-1:0]        in_xf,

  output reg                         out_valid,
  input  wire                        out_ready,
  output reg  [15:0]                 out_sample_id,
  output reg  signed [DW-1:0]        out_y,

  output reg  [$clog2(CTRL_LEN)-1:0] xf_rd_addr,
  input  wire signed [DW-1:0]        xf_rd_data,
  output reg  [$clog2(CTRL_LEN)-1:0] w_rd_addr,
  input  wire signed [DW-1:0]        w_rd_data,
  output reg                         w_wr_en,
  output reg  [$clog2(CTRL_LEN)-1:0] w_wr_addr,
  output reg  signed [DW-1:0]        w_wr_data,

  output reg                         busy
);
  localparam integer CW = $clog2(CTRL_LEN);

  reg [CW:0] k;
  reg [CW-1:0] wr_ptr_r;
  reg [15:0] sample_id_r;
  reg signed [DW-1:0] err_r, y_r;

  function automatic signed [DW-1:0] sat24(input signed [63:0] x);
    begin
      if (x > 24'sh7FFFFF)       sat24 = 24'sh7FFFFF;
      else if (x < -24'sh800000) sat24 = -24'sh800000;
      else                       sat24 = x[DW-1:0];
    end
  endfunction

  function automatic signed [DW-1:0] mul_q23;
    input signed [DW-1:0] a;
    input signed [DW-1:0] b;
    signed [63:0] p;
    begin
      p = $signed(a) * $signed(b);
      mul_q23 = sat24(p >>> Q);
    end
  endfunction

  function automatic [CW-1:0] wrap_sub;
    input [CW-1:0] base;
    input [CW:0] idx_i;
    integer tmp;
    begin
      tmp = base - idx_i;
      while (tmp < 0) tmp = tmp + CTRL_LEN;
      wrap_sub = tmp[CW-1:0];
    end
  endfunction

  assign in_ready = !busy && (!out_valid || out_ready);

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      busy          <= 1'b0;
      out_valid     <= 1'b0;
      out_sample_id <= 16'd0;
      out_y         <= {DW{1'b0}};
      xf_rd_addr    <= {CW{1'b0}};
      w_rd_addr     <= {CW{1'b0}};
      w_wr_en       <= 1'b0;
      w_wr_addr     <= {CW{1'b0}};
      w_wr_data     <= {DW{1'b0}};
      k             <= {(CW+1){1'b0}};
      wr_ptr_r      <= {CW{1'b0}};
      sample_id_r   <= 16'd0;
      err_r         <= {DW{1'b0}};
      y_r           <= {DW{1'b0}};
    end else begin
      w_wr_en <= 1'b0;
      if (out_valid && out_ready)
        out_valid <= 1'b0;

      if (!busy) begin
        if (in_valid && in_ready) begin
          busy        <= 1'b1;
          k           <= {(CW+1){1'b0}};
          wr_ptr_r    <= in_x_wr_ptr;
          sample_id_r <= in_sample_id;
          err_r       <= in_err;
          y_r         <= in_y;
          xf_rd_addr  <= wrap_sub(in_x_wr_ptr, {(CW+1){1'b0}});
          w_rd_addr   <= {CW{1'b0}};
        end
      end else begin
        w_wr_en   <= 1'b1;
        w_wr_addr <= k[CW-1:0];
        w_wr_data <= sat24($signed(w_rd_data) +
                           $signed(mul_q23(MU_ANC_Q23, mul_q23(err_r, xf_rd_data))));

        if (k == CTRL_LEN-1) begin
          busy          <= 1'b0;
          out_valid     <= 1'b1;
          out_sample_id <= sample_id_r;
          out_y         <= y_r;
        end else begin
          k         <= k + 1'b1;
          xf_rd_addr<= wrap_sub(wr_ptr_r, k + 1'b1);
          w_rd_addr <= k + 1'b1;
        end
      end
    end
  end
endmodule
'''

files["id_stage_zhat.sv"] = r'''
module id_stage_zhat #(
  parameter integer DW       = 24,
  parameter integer Q        = 23,
  parameter integer PATH_LEN = 750
)(
  input  wire                        clk,
  input  wire                        rst_n,

  input  wire                        in_valid,
  output wire                        in_ready,
  input  wire [15:0]                 in_sample_id,
  input  wire [$clog2(PATH_LEN)-1:0] in_u_wr_ptr,
  input  wire signed [DW-1:0]        in_mic,
  input  wire [63:0]                 in_pwr,

  output reg                         out_valid,
  input  wire                        out_ready,
  output reg  [15:0]                 out_sample_id,
  output reg  [$clog2(PATH_LEN)-1:0] out_u_wr_ptr,
  output reg  signed [DW-1:0]        out_eid,
  output reg  [63:0]                 out_pwr,

  output reg  [$clog2(PATH_LEN)-1:0] u_rd_addr,
  input  wire signed [DW-1:0]        u_rd_data,
  output reg  [$clog2(PATH_LEN)-1:0] shat_rd_addr,
  input  wire signed [DW-1:0]        shat_rd_data,

  output reg                         busy
);
  localparam integer PW = $clog2(PATH_LEN);

  reg [PW:0] k;
  reg [PW-1:0] wr_ptr_r;
  reg [15:0] sample_id_r;
  reg signed [DW-1:0] mic_r;
  reg [63:0] pwr_r;
  reg signed [63:0] acc;

  function automatic signed [DW-1:0] sat24(input signed [63:0] x);
    begin
      if (x > 24'sh7FFFFF)       sat24 = 24'sh7FFFFF;
      else if (x < -24'sh800000) sat24 = -24'sh800000;
      else                       sat24 = x[DW-1:0];
    end
  endfunction

  function automatic [PW-1:0] wrap_sub;
    input [PW-1:0] base;
    input [PW:0] idx_i;
    integer tmp;
    begin
      tmp = base - idx_i;
      while (tmp < 0) tmp = tmp + PATH_LEN;
      wrap_sub = tmp[PW-1:0];
    end
  endfunction

  assign in_ready = !busy && (!out_valid || out_ready);

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      busy          <= 1'b0;
      out_valid     <= 1'b0;
      out_sample_id <= 16'd0;
      out_u_wr_ptr  <= {PW{1'b0}};
      out_eid       <= {DW{1'b0}};
      out_pwr       <= 64'd0;
      u_rd_addr     <= {PW{1'b0}};
      shat_rd_addr  <= {PW{1'b0}};
      k             <= {(PW+1){1'b0}};
      wr_ptr_r      <= {PW{1'b0}};
      sample_id_r   <= 16'd0;
      mic_r         <= {DW{1'b0}};
      pwr_r         <= 64'd0;
      acc           <= 64'd0;
    end else begin
      if (out_valid && out_ready)
        out_valid <= 1'b0;

      if (!busy) begin
        if (in_valid && in_ready) begin
          busy        <= 1'b1;
          k           <= {(PW+1){1'b0}};
          acc         <= 64'd0;
          wr_ptr_r    <= in_u_wr_ptr;
          sample_id_r <= in_sample_id;
          mic_r       <= in_mic;
          pwr_r       <= in_pwr;
          u_rd_addr   <= wrap_sub(in_u_wr_ptr, {(PW+1){1'b0}});
          shat_rd_addr<= {PW{1'b0}};
        end
      end else begin
        acc <= acc + $signed(u_rd_data) * $signed(shat_rd_data);

        if (k == PATH_LEN-1) begin
          busy          <= 1'b0;
          out_valid     <= 1'b1;
          out_sample_id <= sample_id_r;
          out_u_wr_ptr  <= wr_ptr_r;
          out_pwr       <= pwr_r;
          out_eid       <= mic_r - sat24((acc + $signed(u_rd_data) * $signed(shat_rd_data)) >>> Q);
        end else begin
          k            <= k + 1'b1;
          u_rd_addr    <= wrap_sub(wr_ptr_r, k + 1'b1);
          shat_rd_addr <= k + 1'b1;
        end
      end
    end
  end
endmodule
'''

files["id_stage_div.sv"] = r'''
module id_stage_div #(
  parameter integer DW = 24,
  parameter integer Q  = 23,
  parameter signed [DW-1:0] MU_ID_Q23 = 24'sd838861
)(
  input  wire         clk,
  input  wire         rst_n,

  input  wire         in_valid,
  output wire         in_ready,
  input  wire [15:0]  in_sample_id,
  input  wire [15:0]  in_u_wr_ptr,
  input  wire signed [DW-1:0] in_eid,
  input  wire [63:0]  in_pwr,

  output reg          out_valid,
  input  wire         out_ready,
  output reg  [15:0]  out_sample_id,
  output reg  [15:0]  out_u_wr_ptr,
  output reg  signed [DW-1:0] out_eid,
  output reg  signed [DW-1:0] out_gain,

  output reg          busy
);
  reg div_start;
  wire div_busy, div_done, div_valid, div_dbz;
  wire [63:0] quotient, remainder;
  wire [63:0] dividend = {17'd0, MU_ID_Q23[23:0], 23'd0};
  wire [63:0] pwr_safe = (in_pwr < 64'd1024) ? 64'd1024 : in_pwr;

  reg [15:0] sample_id_r, u_wr_ptr_r;
  reg signed [DW-1:0] eid_r;

  udiv64_seq u_div (
    .clk(clk), .rst_n(rst_n), .start(div_start),
    .dividend(dividend), .divisor(pwr_safe),
    .busy(div_busy), .done(div_done), .valid(div_valid),
    .divide_by_zero(div_dbz), .quotient(quotient), .remainder(remainder)
  );

  assign in_ready = !busy && !out_valid;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      busy          <= 1'b0;
      div_start     <= 1'b0;
      out_valid     <= 1'b0;
      out_sample_id <= 16'd0;
      out_u_wr_ptr  <= 16'd0;
      out_eid       <= {DW{1'b0}};
      out_gain      <= {DW{1'b0}};
      sample_id_r   <= 16'd0;
      u_wr_ptr_r    <= 16'd0;
      eid_r         <= {DW{1'b0}};
    end else begin
      div_start <= 1'b0;
      if (out_valid && out_ready)
        out_valid <= 1'b0;

      if (!busy) begin
        if (in_valid && in_ready) begin
          busy        <= 1'b1;
          div_start   <= 1'b1;
          sample_id_r <= in_sample_id;
          u_wr_ptr_r  <= in_u_wr_ptr;
          eid_r       <= in_eid;
        end
      end else if (div_valid) begin
        busy          <= 1'b0;
        out_valid     <= 1'b1;
        out_sample_id <= sample_id_r;
        out_u_wr_ptr  <= u_wr_ptr_r;
        out_eid       <= eid_r;
        out_gain      <= (quotient[63:24] != 0) ? 24'sh7FFFFF : quotient[23:0];
      end
    end
  end
endmodule
'''

files["id_stage_shatupd.sv"] = r'''
module id_stage_shatupd #(
  parameter integer DW       = 24,
  parameter integer Q        = 23,
  parameter integer PATH_LEN = 750
)(
  input  wire                        clk,
  input  wire                        rst_n,

  input  wire                        in_valid,
  output wire                        in_ready,
  input  wire [15:0]                 in_sample_id,
  input  wire [$clog2(PATH_LEN)-1:0] in_u_wr_ptr,
  input  wire signed [DW-1:0]        in_eid,
  input  wire signed [DW-1:0]        in_gain,

  output reg                         out_valid,
  input  wire                        out_ready,
  output reg  [15:0]                 out_sample_id,

  output reg  [$clog2(PATH_LEN)-1:0] u_rd_addr,
  input  wire signed [DW-1:0]        u_rd_data,
  output reg  [$clog2(PATH_LEN)-1:0] shat_rd_addr,
  input  wire signed [DW-1:0]        shat_rd_data,
  output reg                         shat_wr_en,
  output reg  [$clog2(PATH_LEN)-1:0] shat_wr_addr,
  output reg  signed [DW-1:0]        shat_wr_data,

  output reg                         busy
);
  localparam integer PW = $clog2(PATH_LEN);

  reg [PW:0] k;
  reg [PW-1:0] wr_ptr_r;
  reg [15:0] sample_id_r;
  reg signed [DW-1:0] eid_r, gain_r;

  function automatic signed [DW-1:0] sat24(input signed [63:0] x);
    begin
      if (x > 24'sh7FFFFF)       sat24 = 24'sh7FFFFF;
      else if (x < -24'sh800000) sat24 = -24'sh800000;
      else                       sat24 = x[DW-1:0];
    end
  endfunction

  function automatic signed [DW-1:0] mul_q23;
    input signed [DW-1:0] a;
    input signed [DW-1:0] b;
    signed [63:0] p;
    begin
      p = $signed(a) * $signed(b);
      mul_q23 = sat24(p >>> Q);
    end
  endfunction

  function automatic [PW-1:0] wrap_sub;
    input [PW-1:0] base;
    input [PW:0] idx_i;
    integer tmp;
    begin
      tmp = base - idx_i;
      while (tmp < 0) tmp = tmp + PATH_LEN;
      wrap_sub = tmp[PW-1:0];
    end
  endfunction

  assign in_ready = !busy && (!out_valid || out_ready);

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      busy          <= 1'b0;
      out_valid     <= 1'b0;
      out_sample_id <= 16'd0;
      u_rd_addr     <= {PW{1'b0}};
      shat_rd_addr  <= {PW{1'b0}};
      shat_wr_en    <= 1'b0;
      shat_wr_addr  <= {PW{1'b0}};
      shat_wr_data  <= {DW{1'b0}};
      k             <= {(PW+1){1'b0}};
      wr_ptr_r      <= {PW{1'b0}};
      sample_id_r   <= 16'd0;
      eid_r         <= {DW{1'b0}};
      gain_r        <= {DW{1'b0}};
    end else begin
      shat_wr_en <= 1'b0;
      if (out_valid && out_ready)
        out_valid <= 1'b0;

      if (!busy) begin
        if (in_valid && in_ready) begin
          busy        <= 1'b1;
          k           <= {(PW+1){1'b0}};
          wr_ptr_r    <= in_u_wr_ptr;
          sample_id_r <= in_sample_id;
          eid_r       <= in_eid;
          gain_r      <= in_gain;
          u_rd_addr   <= wrap_sub(in_u_wr_ptr, {(PW+1){1'b0}});
          shat_rd_addr<= {PW{1'b0}};
        end
      end else begin
        shat_wr_en   <= 1'b1;
        shat_wr_addr <= k[PW-1:0];
        shat_wr_data <= sat24($signed(shat_rd_data) +
                              $signed(mul_q23(gain_r, mul_q23(eid_r, u_rd_data))));

        if (k == PATH_LEN-1) begin
          busy          <= 1'b0;
          out_valid     <= 1'b1;
          out_sample_id <= sample_id_r;
        end else begin
          k            <= k + 1'b1;
          u_rd_addr    <= wrap_sub(wr_ptr_r, k + 1'b1);
          shat_rd_addr <= k + 1'b1;
        end
      end
    end
  end
endmodule
'''

files["anc_pipe_top.sv"] = r'''
module anc_pipe_top #(
  parameter integer DW       = 24,
  parameter integer Q        = 23,
  parameter integer PATH_LEN = 750,
  parameter integer CTRL_LEN = 1050,
  parameter signed [DW-1:0] MU_ID_Q23  = 24'sd838861,
  parameter signed [DW-1:0] MU_ANC_Q23 = 24'sd280,
  parameter integer FIFO_DEPTH = 4
)(
  input  wire                  clk,
  input  wire                  rst_n,
  input  wire                  sample_tick,
  input  wire                  mode_id,
  input  wire signed [DW-1:0]  probe_in,
  input  wire signed [DW-1:0]  mic_in,
  input  wire signed [DW-1:0]  x_in,
  input  wire signed [DW-1:0]  err_in,
  output wire signed [DW-1:0]  y_out,
  output wire                  y_valid,
  output wire                  ovf_drop
);
  localparam integer CW = $clog2(CTRL_LEN);
  localparam integer PW = $clog2(PATH_LEN);

  reg [15:0] sample_id;
  reg [CW-1:0] x_wr_ptr;
  reg [PW-1:0] u_wr_ptr;
  reg [63:0] pwr_run;

  reg signed [DW-1:0] x_hist_a [0:CTRL_LEN-1];
  reg signed [DW-1:0] x_hist_b [0:CTRL_LEN-1];
  reg signed [DW-1:0] xf_hist  [0:CTRL_LEN-1];
  reg signed [DW-1:0] w_mem    [0:CTRL_LEN-1];
  reg signed [DW-1:0] u_hist   [0:PATH_LEN-1];
  reg signed [DW-1:0] shat_mem [0:PATH_LEN-1];

  integer i;

  function automatic signed [DW-1:0] sat24(input signed [63:0] x);
    begin
      if (x > 24'sh7FFFFF)       sat24 = 24'sh7FFFFF;
      else if (x < -24'sh800000) sat24 = -24'sh800000;
      else                       sat24 = x[DW-1:0];
    end
  endfunction

  function automatic signed [DW-1:0] mul_q23;
    input signed [DW-1:0] a;
    input signed [DW-1:0] b;
    signed [63:0] p;
    begin
      p = $signed(a) * $signed(b);
      mul_q23 = sat24(p >>> Q);
    end
  endfunction

  // ingress FIFOs
  wire anc_ing_full, anc_ing_empty;
  wire [15:0] anc_ing_sample_id;
  wire [CW-1:0] anc_ing_x_wr_ptr;
  wire signed [DW-1:0] anc_ing_err;
  wire [15:0+CW+DW-1:0] anc_ing_rd_data;
  reg anc_ing_wr, anc_ing_rd;
  reg [15:0+CW+DW-1:0] anc_ing_wr_data;

  simple_sync_fifo #(.WIDTH(16+CW+DW), .DEPTH(FIFO_DEPTH)) u_anc_ing_fifo (
    .clk(clk), .rst_n(rst_n),
    .wr_en(anc_ing_wr), .wr_data(anc_ing_wr_data), .full(anc_ing_full),
    .rd_en(anc_ing_rd), .rd_data(anc_ing_rd_data), .empty(anc_ing_empty), .count()
  );
  assign {anc_ing_sample_id, anc_ing_x_wr_ptr, anc_ing_err} = anc_ing_rd_data;

  wire id_ing_full, id_ing_empty;
  wire [15:0] id_ing_sample_id;
  wire [PW-1:0] id_ing_u_wr_ptr;
  wire signed [DW-1:0] id_ing_mic;
  wire [63:0] id_ing_pwr;
  wire [15:0+PW+DW+64-1:0] id_ing_rd_data;
  reg id_ing_wr, id_ing_rd;
  reg [15:0+PW+DW+64-1:0] id_ing_wr_data;

  simple_sync_fifo #(.WIDTH(16+PW+DW+64), .DEPTH(FIFO_DEPTH)) u_id_ing_fifo (
    .clk(clk), .rst_n(rst_n),
    .wr_en(id_ing_wr), .wr_data(id_ing_wr_data), .full(id_ing_full),
    .rd_en(id_ing_rd), .rd_data(id_ing_rd_data), .empty(id_ing_empty), .count()
  );
  assign {id_ing_sample_id, id_ing_u_wr_ptr, id_ing_mic, id_ing_pwr} = id_ing_rd_data;

  // stage1 anc ydot -> stage2 xf
  wire s1_out_valid, s1_in_ready, s1_busy;
  wire [15:0] s1_out_sample_id;
  wire [CW-1:0] s1_out_x_wr_ptr;
  wire signed [DW-1:0] s1_out_err, s1_out_y;
  reg s1_out_ready;

  wire [CW-1:0] s1_x_addr, s1_w_addr;
  wire signed [DW-1:0] s1_x_data = x_hist_a[s1_x_addr];
  wire signed [DW-1:0] s1_w_data = w_mem[s1_w_addr];

  anc_stage_ydot #(.DW(DW), .Q(Q), .CTRL_LEN(CTRL_LEN)) u_s1_ydot (
    .clk(clk), .rst_n(rst_n),
    .in_valid(!anc_ing_empty), .in_ready(s1_in_ready),
    .in_sample_id(anc_ing_sample_id), .in_x_wr_ptr(anc_ing_x_wr_ptr), .in_err(anc_ing_err),
    .out_valid(s1_out_valid), .out_ready(s1_out_ready),
    .out_sample_id(s1_out_sample_id), .out_x_wr_ptr(s1_out_x_wr_ptr),
    .out_err(s1_out_err), .out_y(s1_out_y),
    .x_rd_addr(s1_x_addr), .x_rd_data(s1_x_data), .w_rd_addr(s1_w_addr), .w_rd_data(s1_w_data),
    .busy(s1_busy)
  );
  always @(*) anc_ing_rd = s1_in_ready && !anc_ing_empty;

  // stage2 anc xf -> stage3 wupd
  wire s2_out_valid, s2_in_ready, s2_busy;
  wire [15:0] s2_out_sample_id;
  wire [CW-1:0] s2_out_x_wr_ptr;
  wire signed [DW-1:0] s2_out_err, s2_out_y, s2_out_xf;
  reg s2_out_ready;

  wire [CW-1:0] s2_x_addr, s2_xf_wr_addr;
  wire [PW-1:0] s2_shat_addr;
  wire signed [DW-1:0] s2_x_data = x_hist_b[s2_x_addr];
  wire signed [DW-1:0] s2_shat_data = shat_mem[s2_shat_addr];
  wire s2_xf_wr_en;
  wire signed [DW-1:0] s2_xf_wr_data;

  anc_stage_xfdot #(.DW(DW), .Q(Q), .PATH_LEN(PATH_LEN), .CTRL_LEN(CTRL_LEN)) u_s2_xfdot (
    .clk(clk), .rst_n(rst_n),
    .in_valid(s1_out_valid), .in_ready(s2_in_ready),
    .in_sample_id(s1_out_sample_id), .in_x_wr_ptr(s1_out_x_wr_ptr),
    .in_err(s1_out_err), .in_y(s1_out_y),
    .out_valid(s2_out_valid), .out_ready(s2_out_ready),
    .out_sample_id(s2_out_sample_id), .out_x_wr_ptr(s2_out_x_wr_ptr),
    .out_err(s2_out_err), .out_y(s2_out_y), .out_xf(s2_out_xf),
    .x_rd_addr(s2_x_addr), .x_rd_data(s2_x_data),
    .shat_rd_addr(s2_shat_addr), .shat_rd_data(s2_shat_data),
    .xf_wr_en(s2_xf_wr_en), .xf_wr_addr(s2_xf_wr_addr), .xf_wr_data(s2_xf_wr_data),
    .busy(s2_busy)
  );
  always @(*) s1_out_ready = s2_in_ready;

  // stage3 anc w update -> y output
  wire s3_out_valid, s3_in_ready, s3_busy;
  wire [15:0] s3_out_sample_id;
  wire signed [DW-1:0] s3_out_y;
  wire [CW-1:0] s3_xf_addr, s3_w_addr, s3_w_wr_addr;
  wire signed [DW-1:0] s3_xf_data = xf_hist[s3_xf_addr];
  wire signed [DW-1:0] s3_w_data = w_mem[s3_w_addr];
  wire s3_w_wr_en;
  wire signed [DW-1:0] s3_w_wr_data;

  anc_stage_wupd #(.DW(DW), .Q(Q), .CTRL_LEN(CTRL_LEN), .MU_ANC_Q23(MU_ANC_Q23)) u_s3_wupd (
    .clk(clk), .rst_n(rst_n),
    .in_valid(s2_out_valid), .in_ready(s3_in_ready),
    .in_sample_id(s2_out_sample_id), .in_x_wr_ptr(s2_out_x_wr_ptr),
    .in_err(s2_out_err), .in_y(s2_out_y), .in_xf(s2_out_xf),
    .out_valid(s3_out_valid), .out_ready(1'b1),
    .out_sample_id(s3_out_sample_id), .out_y(s3_out_y),
    .xf_rd_addr(s3_xf_addr), .xf_rd_data(s3_xf_data),
    .w_rd_addr(s3_w_addr), .w_rd_data(s3_w_data),
    .w_wr_en(s3_w_wr_en), .w_wr_addr(s3_w_wr_addr), .w_wr_data(s3_w_wr_data),
    .busy(s3_busy)
  );
  always @(*) s2_out_ready = s3_in_ready;
  assign y_valid = s3_out_valid;
  assign y_out   = s3_out_y;

  // ID stage1 zhat -> stage2 div -> stage3 shat update
  wire id1_out_valid, id1_in_ready, id1_busy;
  wire [15:0] id1_out_sample_id;
  wire [PW-1:0] id1_out_u_wr_ptr;
  wire signed [DW-1:0] id1_out_eid;
  wire [63:0] id1_out_pwr;
  reg id1_out_ready;

  wire [PW-1:0] id1_u_addr, id1_shat_addr;
  wire signed [DW-1:0] id1_u_data = u_hist[id1_u_addr];
  wire signed [DW-1:0] id1_shat_data = shat_mem[id1_shat_addr];

  id_stage_zhat #(.DW(DW), .Q(Q), .PATH_LEN(PATH_LEN)) u_id1_zhat (
    .clk(clk), .rst_n(rst_n),
    .in_valid(!id_ing_empty), .in_ready(id1_in_ready),
    .in_sample_id(id_ing_sample_id), .in_u_wr_ptr(id_ing_u_wr_ptr), .in_mic(id_ing_mic), .in_pwr(id_ing_pwr),
    .out_valid(id1_out_valid), .out_ready(id1_out_ready),
    .out_sample_id(id1_out_sample_id), .out_u_wr_ptr(id1_out_u_wr_ptr),
    .out_eid(id1_out_eid), .out_pwr(id1_out_pwr),
    .u_rd_addr(id1_u_addr), .u_rd_data(id1_u_data),
    .shat_rd_addr(id1_shat_addr), .shat_rd_data(id1_shat_data),
    .busy(id1_busy)
  );
  always @(*) id_ing_rd = id1_in_ready && !id_ing_empty;

  wire id2_out_valid, id2_in_ready, id2_busy;
  wire [15:0] id2_out_sample_id;
  wire [15:0] id2_out_u_wr_ptr;
  wire signed [DW-1:0] id2_out_eid, id2_out_gain;
  reg id2_out_ready;

  id_stage_div #(.DW(DW), .Q(Q), .MU_ID_Q23(MU_ID_Q23)) u_id2_div (
    .clk(clk), .rst_n(rst_n),
    .in_valid(id1_out_valid), .in_ready(id2_in_ready),
    .in_sample_id(id1_out_sample_id), .in_u_wr_ptr(id1_out_u_wr_ptr),
    .in_eid(id1_out_eid), .in_pwr(id1_out_pwr),
    .out_valid(id2_out_valid), .out_ready(id2_out_ready),
    .out_sample_id(id2_out_sample_id), .out_u_wr_ptr(id2_out_u_wr_ptr),
    .out_eid(id2_out_eid), .out_gain(id2_out_gain),
    .busy(id2_busy)
  );
  always @(*) id1_out_ready = id2_in_ready;

  wire id3_out_valid, id3_in_ready, id3_busy;
  wire [15:0] id3_out_sample_id;
  wire [PW-1:0] id3_u_addr, id3_shat_addr, id3_shat_wr_addr;
  wire signed [DW-1:0] id3_u_data = u_hist[id3_u_addr];
  wire signed [DW-1:0] id3_shat_data = shat_mem[id3_shat_addr];
  wire id3_shat_wr_en;
  wire signed [DW-1:0] id3_shat_wr_data;

  id_stage_shatupd #(.DW(DW), .Q(Q), .PATH_LEN(PATH_LEN)) u_id3_upd (
    .clk(clk), .rst_n(rst_n),
    .in_valid(id2_out_valid), .in_ready(id3_in_ready),
    .in_sample_id(id2_out_sample_id), .in_u_wr_ptr(id2_out_u_wr_ptr[PW-1:0]),
    .in_eid(id2_out_eid), .in_gain(id2_out_gain),
    .out_valid(id3_out_valid), .out_ready(1'b1),
    .out_sample_id(id3_out_sample_id),
    .u_rd_addr(id3_u_addr), .u_rd_data(id3_u_data),
    .shat_rd_addr(id3_shat_addr), .shat_rd_data(id3_shat_data),
    .shat_wr_en(id3_shat_wr_en), .shat_wr_addr(id3_shat_wr_addr), .shat_wr_data(id3_shat_wr_data),
    .busy(id3_busy)
  );
  always @(*) id2_out_ready = id3_in_ready;

  assign ovf_drop = (mode_id && id_ing_full) || (!mode_id && anc_ing_full);

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      sample_id <= 16'd0;
      x_wr_ptr  <= {CW{1'b0}};
      u_wr_ptr  <= {PW{1'b0}};
      pwr_run   <= 64'd1024;
      anc_ing_wr <= 1'b0;
      id_ing_wr  <= 1'b0;
      anc_ing_wr_data <= {(16+CW+DW){1'b0}};
      id_ing_wr_data  <= {(16+PW+DW+64){1'b0}};
      for (i = 0; i < CTRL_LEN; i = i + 1) begin
        x_hist_a[i] <= {DW{1'b0}};
        x_hist_b[i] <= {DW{1'b0}};
        xf_hist[i]  <= {DW{1'b0}};
        w_mem[i]    <= {DW{1'b0}};
      end
      for (i = 0; i < PATH_LEN; i = i + 1) begin
        u_hist[i]   <= {DW{1'b0}};
        shat_mem[i] <= {DW{1'b0}};
      end
    end else begin
      anc_ing_wr <= 1'b0;
      id_ing_wr  <= 1'b0;

      if (sample_tick && !mode_id && !anc_ing_full) begin
        x_hist_a[x_wr_ptr] <= x_in;
        x_hist_b[x_wr_ptr] <= x_in;
        anc_ing_wr         <= 1'b1;
        anc_ing_wr_data    <= {sample_id, x_wr_ptr, err_in};
        x_wr_ptr           <= (x_wr_ptr == CTRL_LEN-1) ? {CW{1'b0}} : (x_wr_ptr + 1'b1);
        sample_id          <= sample_id + 16'd1;
      end

      if (sample_tick && mode_id && !id_ing_full) begin
        reg signed [DW-1:0] old_u;
        old_u = u_hist[u_wr_ptr];
        u_hist[u_wr_ptr] <= probe_in;
        pwr_run          <= pwr_run + $signed(probe_in) * $signed(probe_in)
                                    - $signed(old_u)   * $signed(old_u);
        id_ing_wr        <= 1'b1;
        id_ing_wr_data   <= {sample_id, u_wr_ptr, mic_in, pwr_run};
        u_wr_ptr         <= (u_wr_ptr == PATH_LEN-1) ? {PW{1'b0}} : (u_wr_ptr + 1'b1);
        sample_id        <= sample_id + 16'd1;
      end

      if (s2_xf_wr_en)
        xf_hist[s2_xf_wr_addr] <= s2_xf_wr_data;

      if (s3_w_wr_en)
        w_mem[s3_w_wr_addr] <= s3_w_wr_data;

      if (id3_shat_wr_en)
        shat_mem[id3_shat_wr_addr] <= id3_shat_wr_data;
    end
  end
endmodule
'''

for name, content in files.items():
    (base / name).write_text(content)

# zip
import zipfile
zip_path = Path("/mnt/data/anc_pipe_rtl_modules.zip")
with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as z:
    for name in files:
        z.write(base / name, arcname=name)

print(str(zip_path))
print("\n".join(sorted(files)))
