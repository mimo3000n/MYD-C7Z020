`timescale 1ns / 1ps
// tb_alu8_ref.v - alu8_ref gegen das unveraenderte ALU-RTL aus 04_alu_8bit
// (tb/ref_alu_8bit_04.v) ueber alle 16 x 2 x 65536 = 2 097 152 Vektoren,
// dazu die Schreibmaske upd gegen die Tabelle der Spezifikation 04.
module tb_alu8_ref;
    reg  [7:0] a, b;
    reg  [3:0] op;
    reg        cin;
    wire [7:0] r, y04;
    wire [3:0] flags, upd;
    wire       z04, n04, c04, v04;
    integer pass_cnt = 0, fail_cnt = 0;
    integer i, o, bad, shown;
    reg [3:0] exp_upd;
    reg [1023:0] msg;

    alu8_ref  dut (.a(a), .b(b), .op(op), .cin(cin), .r(r), .flags(flags), .upd(upd));
    alu_8bit  r04 (.A(a), .B(b), .op(op), .cin(cin), .Y(y04), .Z(z04), .N(n04), .C(c04), .V(v04));

    task check_cond;
        input          cond;
        input [1023:0] m;
        begin
            if (cond) pass_cnt = pass_cnt + 1;
            else begin fail_cnt = fail_cnt + 1; $display("FAIL: %0s", m); end
        end
    endtask

    task set_vec;   // a, b, op, cin setzen und auswerten
        input [7:0] ta, tb_;
        input [3:0] top;
        input       tc;
        begin a = ta; b = tb_; op = top; cin = tc; #1; end
    endtask

    initial begin
        shown = 0;
        for (o = 0; o < 16; o = o + 1) begin
            bad = 0;
            for (i = 0; i < 131072; i = i + 1) begin
                {cin, b, a} = i[16:0]; op = o; #1;
                if ({r, flags} !== {y04, n04, z04, c04, v04}) begin
                    bad = bad + 1;
                    if (shown < 8) begin
                        shown = shown + 1;
                        $display("  op=%h cin=%b a=%h b=%h: ref %h/%b  04 %h/%b", op, cin, a, b,
                                 r, flags, y04, {n04, z04, c04, v04});
                    end
                end
            end
            $sformat(msg, "R%0d: op %0h gleich 04 (131072 Vektoren, Fehler %0d)", o + 1, o, bad);
            check_cond(bad == 0, msg);
            exp_upd = (o <= 3 || o == 13 || o == 14) ? 4'b1111 : (o >= 8 && o <= 12) ? 4'b1110 : 4'b1100;
            $sformat(msg, "U%0d: op %0h upd == %b (Spezifikation 04)", o + 1, o, exp_upd);
            check_cond(upd === exp_upd, msg);
        end
        set_vec(8'hFF, 8'h01, 4'h0, 1'b0);
        check_cond(r == 8'h00 && flags == 4'b0110, "K1: FF + 01 -> 00, Z=1 C=1");
        set_vec(8'h7F, 8'h01, 4'h0, 1'b0);
        check_cond(r == 8'h80 && flags == 4'b1001, "K2: 7F + 01 -> 80, N=1 V=1");
        set_vec(8'h00, 8'h01, 4'h2, 1'b0);
        check_cond(r == 8'hFF && flags == 4'b1000, "K3: 00 - 01 -> FF, N=1 C=0 (Borgen)");
        set_vec(8'h80, 8'h01, 4'h2, 1'b0);
        check_cond(r == 8'h7F && flags == 4'b0011, "K4: 80 - 01 -> 7F, C=1 V=1");
        set_vec(8'h00, 8'h00, 4'h3, 1'b0);
        check_cond(r == 8'hFF && flags == 4'b1000, "K5: SBC 00 - 00 - 1 -> FF, C=0");
        set_vec(8'hC0, 8'h00, 4'h8, 1'b0);
        check_cond(r == 8'h80 && flags == 4'b1010, "K6: LSL C0 -> 80, C=1 V=0");
        $display("Summary: %0d/%0d passed (failed=%0d)", pass_cnt, pass_cnt + fail_cnt, fail_cnt);
        $finish;
    end
endmodule
