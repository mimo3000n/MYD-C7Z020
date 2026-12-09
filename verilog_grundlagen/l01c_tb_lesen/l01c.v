// l01c.v - Mux (kombinatorisch) mit einem Flipflop dahinter
module l01c (
    input  wire       clk,
    input  wire       s,
    input  wire [3:0] a,
    input  wire [3:0] b,
    output wire [3:0] m,   // sofort: s = 1 -> a, s = 0 -> b
    output reg  [3:0] q    // m, aber erst bei der steigenden Flanke uebernommen
);
    assign m = s ? a : b;
    always @(posedge clk)
        q <= m;
endmodule
