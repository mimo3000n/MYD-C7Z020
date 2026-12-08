`timescale 1ns / 1ps
// tb_alu4_slice.v - vollstaendiger Test der 4-Bit-Scheibe gegen ein Ganzzahlmodell
// 16 a x 16 b x 2 cin x 2 sr_in x 6 Modi (Addierer, 4 x Logik, rechts) = 6144 Vektoren
module tb_alu4_slice;
    reg  [3:0] a, b;
    reg        cin, sr_in;
    reg  [1:0] mode, lop;
    wire [3:0] f;
    wire       cout, c3, p, g, z, sr_out;
    integer pass_cnt = 0, fail_cnt = 0;
    integer i, m, bad_sum, bad_c3, bad_pg, bad_log, bad_shr, bad_z, bad_cz, bad_so;
    reg [4:0] e;
    reg [3:0] ef;

    alu4_slice dut (.a(a), .b(b), .cin(cin), .mode(mode), .lop(lop), .sr_in(sr_in),
                    .f(f), .cout(cout), .c3(c3), .p(p), .g(g), .z(z), .sr_out(sr_out));

    task check_cond;
        input          cond;
        input [1023:0] msg;
        begin
            if (cond) pass_cnt = pass_cnt + 1;
            else begin fail_cnt = fail_cnt + 1; $display("FAIL: %0s", msg); end
        end
    endtask

    initial begin
        bad_sum = 0; bad_c3 = 0; bad_pg = 0; bad_log = 0; bad_shr = 0; bad_z = 0; bad_cz = 0; bad_so = 0;
        for (m = 0; m < 6; m = m + 1) begin
            mode = (m == 0) ? 2'd0 : (m == 5) ? 2'd2 : 2'd1;
            lop  = m - 1;
            for (i = 0; i < 1024; i = i + 1) begin
                {sr_in, cin, b, a} = i[9:0];
                #1;
                if (m == 0) begin
                    e = a + b + cin;
                    if ({cout, f} !== e) bad_sum = bad_sum + 1;
                    if (c3 !== (((a % 8) + (b % 8) + cin) >= 8)) bad_c3 = bad_c3 + 1;
                    if (cout !== (g | (p & cin))) bad_pg = bad_pg + 1;
                end else begin
                    if (m == 5) ef = {sr_in, a[3:1]};
                    else ef = (m == 1) ? (a & b) : (m == 2) ? (a | b) : (m == 3) ? (a ^ b) : ~a;
                    if (f !== ef) begin if (m == 5) bad_shr = bad_shr + 1; else bad_log = bad_log + 1; end
                    if (cout !== 1'b0 || c3 !== 1'b0) bad_cz = bad_cz + 1;
                end
                if (z !== (f == 4'd0)) bad_z = bad_z + 1;
                if (sr_out !== a[0]) bad_so = bad_so + 1;
            end
        end
        check_cond(bad_sum == 0, "S1: Addierer {cout,f} == a+b+cin (1024 Vektoren)");
        check_cond(bad_c3 == 0,  "S2: c3 == Uebertrag in Bit 3");
        check_cond(bad_pg == 0,  "S3: cout == g | p&cin (74182-Identitaet)");
        check_cond(bad_log == 0, "S4: Logikmodus AND/OR/XOR/NOT (4096 Vektoren)");
        check_cond(bad_shr == 0, "S5: rechts f == {sr_in, a[3:1]}");
        check_cond(bad_cz == 0,  "S6: cout = c3 = 0 ausserhalb des Addierers");
        check_cond(bad_z == 0,   "S7: z == (f == 0) in allen Modi");
        check_cond(bad_so == 0,  "S8: sr_out == a[0] in allen Modi");
        mode = 2'd3; a = 4'hF; b = 4'hF; cin = 1'b1; #1;
        check_cond(f == 4'd0 && cout == 1'b0, "S9: Modus 3 (reserviert) liefert 0");
        $display("Summary: %0d/%0d passed (failed=%0d)", pass_cnt, pass_cnt + fail_cnt, fail_cnt);
        $finish;
    end
endmodule
