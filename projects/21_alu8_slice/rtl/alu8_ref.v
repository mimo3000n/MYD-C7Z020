`timescale 1ns / 1ps
// alu8_ref.v - flache 8-Bit-Referenz (Stufe 1), Opcodes wie 04_alu_8bit
// Absichtlich anders formuliert als Scheiben und 04: C als Vergleich
// (Ergebnis > 255 bzw. kein Borgen = A >= y + bw), V als Bereichspruefung
// des vorzeichenbehafteten Ergebnisses, INC/DEC mit y = 1.
// upd = Schreibmaske N Z C V (Spalte "Betroffene Flags" der Spezifikation 04).
module alu8_ref (
    input  wire [7:0] a,
    input  wire [7:0] b,
    input  wire [3:0] op,
    input  wire       cin,
    output reg  [7:0] r,
    output wire [3:0] flags,   // {N, Z, C, V}
    output reg  [3:0] upd      // {N, Z, C, V}
);
    reg               c, v;
    reg               arith, sub, k;
    reg  [7:0]        y;
    reg  [9:0]        u;
    reg  signed [9:0] s;

    always @(*) begin
        r = 8'd0; c = 1'b0; v = 1'b0; upd = 4'b1100;
        arith = 1'b0; sub = 1'b0; k = 1'b0; y = b;
        case (op)
            4'h0: begin arith = 1'b1; end
            4'h1: begin arith = 1'b1; k = cin; end
            4'h2: begin arith = 1'b1; sub = 1'b1; end
            4'h3: begin arith = 1'b1; sub = 1'b1; k = ~cin; end
            4'hD: begin arith = 1'b1; y = 8'd1; end
            4'hE: begin arith = 1'b1; sub = 1'b1; y = 8'd1; end
            default: ;
        endcase
        if (sub) begin
            u = {2'b00, a} - {2'b00, y} - {9'd0, k};
            s = $signed({{2{a[7]}}, a}) - $signed({{2{y[7]}}, y}) - $signed({9'd0, k});
        end else begin
            u = {2'b00, a} + {2'b00, y} + {9'd0, k};
            s = $signed({{2{a[7]}}, a}) + $signed({{2{y[7]}}, y}) + $signed({9'd0, k});
        end
        if (arith) begin
            r   = u[7:0];
            c   = sub ? ({2'b00, a} >= ({2'b00, y} + {9'd0, k})) : (u > 10'd255);
            v   = (s > 10'sd127) || (s < -10'sd128);
            upd = 4'b1111;
        end else begin
            case (op)
                4'h4: r = a & b;
                4'h5: r = a | b;
                4'h6: r = a ^ b;
                4'h7: r = ~a;
                4'h8: begin r = {a[6:0], 1'b0}; c = a[7]; upd = 4'b1110; end
                4'h9: begin r = {1'b0, a[7:1]}; c = a[0]; upd = 4'b1110; end
                4'hA: begin r = {a[7], a[7:1]}; c = a[0]; upd = 4'b1110; end
                4'hB: begin r = {a[6:0], cin};  c = a[7]; upd = 4'b1110; end
                4'hC: begin r = {cin, a[7:1]};  c = a[0]; upd = 4'b1110; end
                default: r = a;   // 4'hF PASS
            endcase
        end
    end

    assign flags = {r[7], (r == 8'd0), c, v};
endmodule
