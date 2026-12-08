`timescale 1ns / 1ps
// alu8_slice_core.v - 8-Bit-ALU aus zwei alu4_slice (Stufe 1, Ripple zwischen den Scheiben)
// Opcodes wie 04_alu_8bit. Fast alles laeuft ueber den Addierer der Scheiben,
// umgeschaltet werden nur B-Eingang und Cin (wie die S-Leitungen des 74181):
//   ADD B,0  ADC B,cin  SUB ~B,1  SBC ~B,cin  LSL A,0  ROL A,cin
//   INC 00,1  DEC FF,0  PASS 00,0
// LSR/ASR/ROR ueber die Rechtsverbindung (Einschub 0 / A7 / cin), C = A0.
// V = c7 ^ c8 der oberen Scheibe, bei LSL/ROL maskiert (wie 04).
// upd = Schreibmaske N Z C V (Spalte "Betroffene Flags" der Spezifikation 04).
module alu8_slice_core (
    input  wire [7:0] a,
    input  wire [7:0] b,
    input  wire [3:0] op,
    input  wire       cin,
    output wire [7:0] r,
    output wire [3:0] flags,   // {N, Z, C, V}
    output reg  [3:0] upd,     // {N, Z, C, V}
    output wire       h,       // Uebertrag zwischen den Scheiben (C4)
    output wire       p_lo, g_lo, p_hi, g_hi,
    output wire       z_lo, z_hi
);
    localparam [1:0] M_ADD = 2'd0, M_LOG = 2'd1, M_SHR = 2'd2;

    reg  [7:0] bx;
    reg        ci, ins, vmask;
    reg  [1:0] mode;
    wire [3:0] f_lo, f_hi;
    wire       c4, c8, c7, so_lo, so_hi, c3_lo;

    always @(*) begin
        bx = b; ci = 1'b0; ins = 1'b0; vmask = 1'b0; mode = M_ADD; upd = 4'b1100;
        case (op)
            4'h0: begin                         upd = 4'b1111; end
            4'h1: begin ci = cin;               upd = 4'b1111; end
            4'h2: begin bx = ~b; ci = 1'b1;     upd = 4'b1111; end
            4'h3: begin bx = ~b; ci = cin;      upd = 4'b1111; end
            4'h4, 4'h5, 4'h6, 4'h7: mode = M_LOG;
            4'h8: begin bx = a; vmask = 1'b1;   upd = 4'b1110; end
            4'h9: begin mode = M_SHR;           upd = 4'b1110; end
            4'hA: begin mode = M_SHR; ins = a[7]; upd = 4'b1110; end
            4'hB: begin bx = a; ci = cin; vmask = 1'b1; upd = 4'b1110; end
            4'hC: begin mode = M_SHR; ins = cin; upd = 4'b1110; end
            4'hD: begin bx = 8'h00; ci = 1'b1;  upd = 4'b1111; end
            4'hE: begin bx = 8'hFF;             upd = 4'b1111; end
            default: bx = 8'h00;                // 4'hF PASS: A + 0 + 0
        endcase
    end

    alu4_slice u_lo (.a(a[3:0]), .b(bx[3:0]), .cin(ci), .mode(mode), .lop(op[1:0]),
                     .sr_in(so_hi), .f(f_lo), .cout(c4), .c3(c3_lo), .p(p_lo), .g(g_lo),
                     .z(z_lo), .sr_out(so_lo));
    alu4_slice u_hi (.a(a[7:4]), .b(bx[7:4]), .cin(c4), .mode(mode), .lop(op[1:0]),
                     .sr_in(ins), .f(f_hi), .cout(c8), .c3(c7), .p(p_hi), .g(g_hi),
                     .z(z_hi), .sr_out(so_hi));

    wire c_flag = (mode == M_SHR) ? so_lo : c8;   // M_LOG: c8 = 0
    wire v_flag = (c7 ^ c8) & ~vmask;             // ausserhalb M_ADD: c7 = c8 = 0

    assign r     = {f_hi, f_lo};
    assign h     = c4;
    assign flags = {f_hi[3], z_hi & z_lo, c_flag, v_flag};
endmodule
