module nlms_gain_div_q23 (
    input  wire         clk,
    input  wire         rst_n,

    input  wire         start,
    input  wire [23:0]  mu_q23,
    input  wire [63:0]  pwr_q23,

    output wire         busy,
    output wire         done,
    output wire         valid,
    output wire         divide_by_zero,

    output reg  [63:0]  gain_q23
);

    wire [63:0] quotient;
    wire [63:0] remainder;

    // numerator = mu_q23 << 23
    wire [63:0] dividend = {17'd0, mu_q23, 23'd0};

    wire [63:0] pwr_safe = (pwr_q23 < 64'd1024) ? 64'd1024 : pwr_q23;

    udiv64_seq u_div (
        .clk            (clk),
        .rst_n          (rst_n),
        .start          (start),
        .dividend       (dividend),
        .divisor        (pwr_safe),
        .busy           (busy),
        .done           (done),
        .valid          (valid),
        .divide_by_zero (divide_by_zero),
        .quotient       (quotient),
        .remainder      (remainder)
    );





    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            gain_q23 <= 64'd0;
        end else if (valid) begin
           gain_q23 <= quotient[63:0];
           // if (quotient[63:24] != 0)
           //     gain_q23 <= 24'h7FFFFF;
           // else
           //     gain_q23 <= quotient[23:0];
        end
    end


endmodule
