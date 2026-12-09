// l01b.v - gleiche Aufgabe, vier Schreibweisen: z = s ? ~x : x
// A: zwei assign, absichtlich "falsch herum" (z zuerst)
module var_a (input wire [3:0] x, input wire s, output wire [3:0] z);
    wire [3:0] y;
    assign z = s ? y : x;
    assign y = ~x;
endmodule
// B: always @(*), richtige Reihenfolge (y zuerst)
module var_b (input wire [3:0] x, input wire s, output reg [3:0] z);
    reg [3:0] y;
    always @(*) begin
        y = ~x;
        z = s ? y : x;
    end
endmodule
// C: always @(*), vertauscht (z zuerst)
module var_c (input wire [3:0] x, input wire s, output reg [3:0] z);
    reg [3:0] y;
    always @(*) begin
        z = s ? y : x;
        y = ~x;
    end
endmodule
// D: getaktet - y und z sind Flipflops, Wechsel nur bei steigender Flanke
module var_d (input wire clk, input wire [3:0] x, input wire s, output reg [3:0] z);
    reg [3:0] y;
    always @(posedge clk) begin
        y <= ~x;
        z <= s ? y : x;
    end
endmodule
