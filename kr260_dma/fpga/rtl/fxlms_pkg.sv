package fxlms_pkg;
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

  function automatic q23_t q23_mul(input q23_t a, input q23_t b);
    logic signed [47:0] mult;
    logic signed [63:0] shifted;
    begin
      mult    = a * b;
      shifted = $signed(mult) >>> FRAC_W;
      q23_mul = sat24(shifted);
    end
  endfunction

  function automatic q23_t q23_mul3(input q23_t a, input q23_t b, input q23_t c);
    logic signed [71:0] mult3;
    logic signed [63:0] shifted;
    begin
      mult3   = a * b * c;
      shifted = $signed(mult3) >>> (2*FRAC_W);
      q23_mul3 = sat24(shifted);
    end
  endfunction
endpackage
