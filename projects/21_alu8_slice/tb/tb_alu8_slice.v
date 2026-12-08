`timescale 1ns / 1ps
// tb_alu8_slice.v - Scheiben-ALU gegen alu8_ref und gegen 04 (tb/ref_alu_8bit_04.v)
// ueber alle 16 x 2 x 65536 = 2 097 152 Vektoren, dazu H, P/G und Z je Scheibe.
module tb_alu8_slice;
    reg  [7:0] a, b;
    reg  [3:0] op;
    reg        cin;
    wire [7:0] r, r_ref, y04;
    wire [3:0] flags, upd, f_ref, u_ref;
    wire       h, p_lo, g_lo, p_hi, g_hi, z_lo, z_hi, z04, n04, c04, v04;
    integer pass_cnt = 0, fail_cnt = 0;
    integer i, o, b_ref, b_04, b_h, b_pg, b_z, shown;
    reg [4:0] e;
    reg [1023:0] msg;

    alu8_slice_core dut (.a(a), .b(b), .op(op), .cin(cin), .r(r), .flags(flags), .upd(upd),
                         .h(h), .p_lo(p_lo), .g_lo(g_lo), .p_hi(p_hi), .g_hi(g_hi),
                         .z_lo(z_lo), .z_hi(z_hi));
    alu8_ref ref0 (.a(a), .b(b), .op(op), .cin(cin), .r(r_ref), .flags(f_ref), .upd(u_ref));
    alu_8bit r04  (.A(a), .B(b), .op(op), .cin(cin), .Y(y04), .Z(z04), .N(n04), .C(c04), .V(v04));

    task check_cond;
        input          cond;
        input [1023:0] m;
        begin
            if (cond) pass_cnt = pass_cnt + 1;
            else begin fail_cnt = fail_cnt + 1; $display("FAIL: %0s", m); end
        end
    endtask

    initial begin
        shown = 0; b_h = 0; b_pg = 0; b_z = 0;
        for (o = 0; o < 16; o = o + 1) begin
            b_ref = 0; b_04 = 0;
            for (i = 0; i < 131072; i = i + 1) begin
                {cin, b, a} = i[16:0]; op = o; #1;
                if ({r, flags, upd} !== {r_ref, f_ref, u_ref}) begin
                    b_ref = b_ref + 1;
                    if (shown < 8) begin
                        shown = shown + 1;
                        $display("  op=%0h cin=%b a=%h b=%h: slice %h/%b/%b  ref %h/%b/%b", op, cin,
                                 a, b, r, flags, upd, r_ref, f_ref, u_ref);
                    end
                end
                if ({r, flags} !== {y04, n04, z04, c04, v04}) b_04 = b_04 + 1;
                if (z_lo !== (r[3:0] == 4'd0) || z_hi !== (r[7:4] == 4'd0)) b_z = b_z + 1;
                if (o <= 3) begin   // H = Halbuebertrag; fuer SUB/SBC kein Halbborgen
                    e = (o <= 1) ? a[3:0] + b[3:0] + (o == 1 ? cin : 1'b0)
                                 : a[3:0] + {1'b0, ~b[3:0]} + (o == 2 ? 1'b1 : cin);   // ~ im Concat: 4 Bit breit
                    if (h !== e[4]) b_h = b_h + 1;
                    if (flags[1] !== (g_hi | (p_hi & h))) b_pg = b_pg + 1;
                end else if (o >= 4 && o <= 7) begin
                    if (h !== 1'b0) b_h = b_h + 1;
                end
            end
            $sformat(msg, "A%0d: op %0h gleich alu8_ref inkl. upd (131072 Vektoren, Fehler %0d)", o + 1, o, b_ref);
            check_cond(b_ref == 0, msg);
            $sformat(msg, "B%0d: op %0h gleich 04 (131072 Vektoren, Fehler %0d)", o + 1, o, b_04);
            check_cond(b_04 == 0, msg);
        end
        check_cond(b_h == 0,  "C1: H = Uebertrag aus der unteren Scheibe (ADD..SBC), 0 bei Logik");
        check_cond(b_pg == 0, "C2: C == G_hi | P_hi & H (74182-Identitaet, ADD..SBC)");
        check_cond(b_z == 0,  "C3: Z_lo/Z_hi == Nibble des Ergebnisses ist 0");
        $display("Summary: %0d/%0d passed (failed=%0d)", pass_cnt, pass_cnt + fail_cnt, fail_cnt);
        $finish;
    end
endmodule
