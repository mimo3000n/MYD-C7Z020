// l01.v - Lektion 1: Vektor, Inverter (~), Auswahl (? :)
module l01 (
    input  wire [3:0] x,   // 4 Leitungen x[3] x[2] x[1] x[0]
    input  wire       s,   // 1 Leitung
    output wire [3:0] y,
    output wire [3:0] z,
    output wire [3:0] w
);
    assign y = ~x;          // jede der 4 Leitungen invertiert
    assign z = s ? y : x;   // s = 1 -> y, s = 0 -> x
    assign w = s ? 4'b1010 : 4'b1000;   // zwei feste Muster
endmodule
