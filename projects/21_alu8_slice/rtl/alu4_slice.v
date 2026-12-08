`timescale 1ns / 1ps
// alu4_slice.v - 4-Bit-ALU-Scheibe, Verhaltensmodell (Stufe 1)
// Vorbild 74181 (Addierer + Logikmodus, P/G fuer 74182) und Am2901
// (Schiebeverbindung zum Nachbarn). Die Auswahl von B-Eingang, Cin und
// Einschub trifft der 8-Bit-Verbund; die Scheibe kennt nur drei Modi.
//   mode 0: Addierer  f = a + b + cin, cout, c3 (Uebertrag in Bit 3)
//   mode 1: Logik     lop 0 AND, 1 OR, 2 XOR, 3 NOT a
//   mode 2: rechts    f = {sr_in, a[3:1]}
// sr_out = a[0] in jedem Modus (Bit fuer die rechte Nachbarscheibe).
// p/g: Gruppen-Propagate/-Generate aus a, b; gelten unabhaengig vom Modus,
// im Addierer gilt cout == g | (p & cin).
module alu4_slice (
    input  wire [3:0] a,
    input  wire [3:0] b,
    input  wire       cin,
    input  wire [1:0] mode,
    input  wire [1:0] lop,
    input  wire       sr_in,
    output reg  [3:0] f,
    output reg        cout,
    output reg        c3,
    output wire       p,
    output wire       g,
    output wire       z,
    output wire       sr_out
);
    wire [3:0] pi = a ^ b;
    wire [3:0] gi = a & b;
    wire [4:0] sum = {1'b0, a} + {1'b0, b} + {4'd0, cin};
    wire [3:0] low = {1'b0, a[2:0]} + {1'b0, b[2:0]} + {3'd0, cin};

    assign p = &pi;
    assign g = gi[3] | (pi[3] & gi[2]) | (&pi[3:2] & gi[1]) | (&pi[3:1] & gi[0]);
    assign z = (f == 4'd0);
    assign sr_out = a[0];

    always @(*) begin
        f    = 4'd0;
        cout = 1'b0;
        c3   = 1'b0;
        case (mode)
            2'd0: begin
                f    = sum[3:0];
                cout = sum[4];
                c3   = low[3];
            end
            2'd1: begin
                case (lop)
                    2'd0: f = a & b;
                    2'd1: f = a | b;
                    2'd2: f = a ^ b;
                    default: f = ~a;
                endcase
            end
            2'd2: f = {sr_in, a[3:1]};
            default: f = 4'd0;
        endcase
    end
endmodule
