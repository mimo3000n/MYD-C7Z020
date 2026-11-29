`timescale 1ns / 1ps

module jk_flipflop_core (
    input  wire clk,
    input  wire rst_n,
    input  wire clk_ce,
    input  wire j,
    input  wire k,
    input  wire preset,
    input  wire clear,
    output reg  q,
    output reg  q_n,
    output wire invalid
);
    wire q_calc = (j & ~q) | (~k & q);

    assign invalid = q & q_n;

    always @(posedge clk) begin
        if (!rst_n) begin
            q   <= 1'b0;
            q_n <= 1'b1;
        end else if (preset && clear) begin
            q   <= 1'b1;
            q_n <= 1'b1;
        end else if (preset) begin
            q   <= 1'b1;
            q_n <= 1'b0;
        end else if (clear) begin
            q   <= 1'b0;
            q_n <= 1'b1;
        end else if (clk_ce) begin
            q   <= q_calc;
            q_n <= ~q_calc;
        end else if (q && q_n) begin
            q   <= 1'b0;
            q_n <= 1'b1;
        end
    end
endmodule
