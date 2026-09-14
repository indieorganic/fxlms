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
    reg [64:0] rem_r;          // 65 bits to hold subtraction intermediate
    reg [6:0]  iter;           // 0..64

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
                // Shift next dividend bit into remainder
                rem_shifted = {rem_r[63:0], dividend_shift[63]};
                rem_sub     = rem_shifted - {1'b0, divisor_r};

                dividend_shift <= {dividend_shift[62:0], 1'b0};

                if (!rem_sub[64]) begin
                    // subtraction succeeded
                    rem_r      <= rem_sub;
                    quotient_r <= {quotient_r[62:0], 1'b1};
                end else begin
                    // subtraction failed, restore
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
