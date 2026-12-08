`timescale 1ns / 1ps
// tb_alu_selftest.v - BIST mit dem echten Scheibenkern
// T1 Volllauf gegen die Python-Signatur, T2-T4 Stuck-at mit analytisch bekannter
// Fehlerzahl, T5 Abbruch, T6 leere opmask.
module tb_alu_selftest;
    localparam [31:0] SIG_FULL = 32'h4E25_4190;   // sw-Modell: alle 16 OPs, keine Injektion
    reg         clk = 1'b0, rst_n = 1'b0, start = 1'b0, abort = 1'b0;
    reg  [15:0] opmask = 16'hFFFF;
    reg  [1:0]  inj_mode = 2'd0;
    reg  [3:0]  inj_sel = 4'd0;
    wire        busy, done, pass, aborted, t_cin, h, p_lo, g_lo, p_hi, g_hi, z_lo, z_hi;
    wire [7:0]  t_a, t_b, d_r;
    wire [3:0]  t_op, d_flags, d_upd;
    wire [31:0] err_cnt, first_out, sig, vec_cnt;
    wire [15:0] err_map;
    wire [20:0] first_in;
    integer pass_cnt = 0, fail_cnt = 0, n;
    reg [1023:0] msg;

    always #5 clk = ~clk;

    alu8_slice_core u_core (.a(t_a), .b(t_b), .op(t_op), .cin(t_cin), .r(d_r), .flags(d_flags),
                            .upd(d_upd), .h(h), .p_lo(p_lo), .g_lo(g_lo), .p_hi(p_hi),
                            .g_hi(g_hi), .z_lo(z_lo), .z_hi(z_hi));
    alu_selftest dut (.clk(clk), .rst_n(rst_n), .start(start), .abort(abort), .opmask(opmask),
                      .inj_mode(inj_mode), .inj_sel(inj_sel), .busy(busy), .done(done),
                      .pass(pass), .aborted(aborted), .t_a(t_a), .t_b(t_b), .t_op(t_op),
                      .t_cin(t_cin), .d_r(d_r), .d_flags(d_flags), .d_upd(d_upd),
                      .err_cnt(err_cnt), .err_map(err_map), .first_in(first_in),
                      .first_out(first_out), .sig(sig), .vec_cnt(vec_cnt));

    task check_cond;
        input          cond;
        input [1023:0] m;
        begin
            if (cond) pass_cnt = pass_cnt + 1;
            else begin fail_cnt = fail_cnt + 1; $display("FAIL: %0s", m); end
        end
    endtask

    task run;   // run OPMASK INJ_MODE INJ_SEL: starten und auf das Ende warten
        input [15:0] m;
        input [1:0]  im;
        input [3:0]  is;
        begin
            opmask = m; inj_mode = im; inj_sel = is;
            @(negedge clk) start = 1'b1;
            @(negedge clk) start = 1'b0;
            wait (!busy);
            @(negedge clk);
        end
    endtask

    initial begin
        repeat (4) @(negedge clk);
        rst_n = 1'b1;
        @(negedge clk);

        run(16'hFFFF, 2'd0, 4'd0);
        $display("  T1: vec=%0d err=%0d sig=%h", vec_cnt, err_cnt, sig);
        check_cond(done && pass && !aborted && err_cnt == 0, "T1: Volllauf done, pass, 0 Fehler");
        check_cond(vec_cnt == 32'd2097152, "T1: 2 097 152 Vektoren");
        check_cond(sig == SIG_FULL, "T1: Signatur == Python-Modell (4E254190)");

        run(16'h0001, 2'd1, 4'd0);   // ADD, R0 stuck-at-0: Fehler, wo R0 = 1
        $sformat(msg, "T2: ADD R0 sa0 -> 65536 Fehler (ist %0d)", err_cnt);
        check_cond(err_cnt == 32'd65536 && !pass && done, msg);
        check_cond(vec_cnt == 32'd131072 && err_map == 16'h0001, "T2: 131072 Vektoren, err_map = 0001");
        check_cond(first_in == 21'h000001, "T2: erster Fehler bei a=01 b=00 cin=0");
        $sformat(msg, "T2: first_out = F001_F000 (ist %h)", first_out);
        check_cond(first_out == 32'hF001_F000, msg);

        run(16'h0002, 2'd2, 4'd10);  // ADC, C stuck-at-1: Fehler, wo a+b+cin <= 255
        $sformat(msg, "T3: ADC C sa1 -> 65536 Fehler (ist %0d)", err_cnt);
        check_cond(err_cnt == 32'd65536 && err_map == 16'h0002, msg);

        run(16'h0010, 2'd2, 4'd9);   // AND, Z stuck-at-1: Fehler, wo a&b != 0
        $sformat(msg, "T4: AND Z sa1 -> 2*(65536-3^8) = 117950 Fehler (ist %0d)", err_cnt);
        check_cond(err_cnt == 32'd117950 && err_map == 16'h0010, msg);

        opmask = 16'hFFFF; inj_mode = 2'd0;
        @(negedge clk) start = 1'b1;
        @(negedge clk) start = 1'b0;
        repeat (1000) @(negedge clk);
        abort = 1'b1;
        @(negedge clk) abort = 1'b0;
        @(negedge clk);
        n = vec_cnt;
        check_cond(!busy && aborted && !done && !pass, "T5: Abbruch -> aborted, nicht done");
        check_cond(n > 900 && n < 1000, "T5: Abbruch nach ~1000 Takten (Zaehler steht)");

        run(16'h0000, 2'd0, 4'd0);
        check_cond(done && !pass && vec_cnt == 0 && !aborted, "T6: leere opmask -> done, kein pass");

        $display("Summary: %0d/%0d passed (failed=%0d)", pass_cnt, pass_cnt + fail_cnt, fail_cnt);
        $finish;
    end
endmodule
