`timescale 1ns / 1ps
// tb_ttl_7474.v - Kern: Gatter- gegen Verhaltensmodell, Kette, Stimulus, Jitter
module tb_ttl_7474;
    reg clk = 0, rst_n = 0, soft_reset = 0, clear_cnt = 0;
    reg [7:0] pins = 8'hCC;              // [0]D1 [1]CP1 [2]PRE1 [3]CLR1, [7:4] FF2
    reg chain = 0, jit_en = 0, gate_run = 1, gate_step = 0, step_clk = 0;
    reg [1:0] policy = 0, jit_p = 1;
    reg [3:0] su_win = 0, ho_win = 0, gate_dly = 0;
    reg gate_inert = 0;
    reg stim_arm = 0, stim_d = 0;
    reg [7:0] stim_off = 0;
    wire [5:0] g1, g2;
    wire st1, st2, q1b, q2b, viol_flag, mism_flag, osc_flag;
    wire [3:0] peff;
    wire [31:0] viol_cnt, mism_cnt;
    wire [15:0] settle_last, settle_max, sw, stim_settle;
    wire s_busy, s_done, s_su, s_ho, s_qb, s_qg, s_osc;
    wire [29:0] p_tg;
    wire [8:0]  p_tin, p_tout;
    wire [15:0] p_lo;
    integer pass_cnt = 0, fail_cnt = 0, i, ok, mx;

    ttl_7474_core dut (.clk(clk), .rst_n(rst_n), .soft_reset(soft_reset), .clear_cnt(clear_cnt),
        .pins_in(pins), .chain(chain), .viol_policy(policy), .setup_win(su_win), .hold_win(ho_win),
        .jit_en(jit_en), .jit_p(jit_p), .gate_run(gate_run), .gate_step(gate_step),
        .gate_dly(gate_dly), .gate_inert(gate_inert), .gate_gd_en(1'b0), .gate_gd(24'd0),
        .step_clk(step_clk), .stim_arm(stim_arm), .stim_offset(stim_off), .stim_d(stim_d),
        .g1(g1), .g2(g2), .stable1(st1), .stable2(st2), .pins_eff(peff), .q1b(q1b), .q2b(q2b),
        .viol_flag(viol_flag), .mism_flag(mism_flag), .osc_flag(osc_flag),
        .viol_cnt(viol_cnt), .mism_cnt(mism_cnt), .settle_last(settle_last),
        .settle_max(settle_max), .status_word(sw), .stim_busy(s_busy), .stim_done(s_done),
        .stim_su(s_su), .stim_ho(s_ho), .stim_qb(s_qb), .stim_qg(s_qg), .stim_osc(s_osc),
        .stim_settle(stim_settle),
        .prof_tg(p_tg), .prof_t_in(p_tin), .prof_t_out(p_tout), .prof_g2lo(p_lo));

    always #5 clk = ~clk;
    wire q1g = g1[4], q1n = g1[5], q2g = g2[4], q2n = g2[5];

    task chk(input cond, input [8*64-1:0] msg);
        begin
            if (cond) pass_cnt = pass_cnt + 1;
            else begin fail_cnt = fail_cnt + 1; $display("FAIL @%0t: %0s", $time, msg); end
        end
    endtask
    task t(input integer m);
        integer j;
        begin for (j = 0; j < m; j = j + 1) begin @(posedge clk); #1; end end
    endtask
    task pulse_cp1;   // CP1 0 -> 1 -> 0 ueber die Pins
        begin pins[1] = 1; t(12); pins[1] = 0; t(12); end
    endtask
    task w1p_clear;
        begin clear_cnt = 1; t(1); clear_cnt = 0; t(1); end
    endtask
    task stim(input [7:0] off, input dv);
        begin
            stim_off = off; stim_d = dv; stim_arm = 1; t(1); stim_arm = 0;
            t(2); while (s_busy) t(1); t(2);
        end
    endtask
    task idle;        // definierte Ausgangslage, Q1 = Q2 = 0
        begin
            pins = 8'hCC; chain = 0; jit_en = 0; gate_run = 1; policy = 0;
            su_win = 0; ho_win = 0; soft_reset = 1; t(1); soft_reset = 0; t(20);
            w1p_clear;
        end
    endtask

    initial begin
        t(3); rst_n = 1; t(20);
        chk(sw == 16'h000A && st1 && st2, "A1: Reset: Q1=Q2=0, Gatter in Ruhe");
        pins[0] = 1; t(5); pins[1] = 1; t(12);
        chk(q1g && !q1n && q1b && settle_last == 16'd3, "A2: CP1 mit D1=1: Q1=1, Einschwingen 3 Schritte");
        pins[1] = 0; t(12);
        pins[0] = 0; t(5); step_clk = 1; t(1); step_clk = 0; t(20);
        chk(!q1g && q1n && !q1b, "A3: step_clk mit D1=0: Q1=0");
        pins[2] = 0; t(8); chk(q1g && !q1n && q1b, "A4: PRE1_n=0: Q1=1 in beiden Modellen");
        pins[2] = 1; pins[3] = 0; t(8); chk(!q1g && q1n && !q1b, "A4: CLR1_n=0: Q1=0");
        pins[0] = 1; t(5); pins[1] = 1; t(10); pins[3] = 1; t(10);
        chk(!q1g && !q1b && st1, "A4: Flanke waehrend CLR1_n=0 wirkt nicht");
        pins[1:0] = 2'b00; pins[3] = 0; t(10);
        pins[2] = 0; t(8); chk(q1g && q1n && sw[1:0] == 2'b11, "A5: PRE1_n=CLR1_n=0: Q1 = /Q1 = 1");
        chk(!mism_flag, "A5: bis hier keine Abweichung");
        pins[3:2] = 2'b11; t(290); ok = 1;
        for (i = 0; i < 10; i = i + 1) begin t(1); if (sw[1:0] != 2'b11) ok = 0; end
        chk(ok, "A6: Statuswort haelt den letzten Ruhewert");
        chk(osc_flag && sw[8] && sw[6] && !st1 && !q1b, "A6: gleichzeitig los: Gatter schwingt, Verhalten Q=0");
        chk(!mism_flag, "A6: Schwingen zaehlt nicht als Abweichung");

        idle; chain = 1; pins[0] = 1; t(5); pulse_cp1;
        chk(q1g && !q2g && q1b && !q2b, "B1: Kette, 1. Flanke: Q1=1, Q2=0");
        pulse_cp1; chk(q1g && q2g && q1b && q2b, "B1: 2. Flanke: Q2=1");
        pins[0] = 0; t(5); pulse_cp1; chk(!q1g && q2g && !q1b && q2b, "B1: D1=0: Q1=0, Q2 noch 1");
        pulse_cp1; chk(!q2g && !q2b && !mism_flag, "B1: Q2 folgt, keine Abweichung");
        chain = 0; pins[4] = 1; t(5); pins[5] = 1; t(12);
        chk(q2g && q2b && !q1g, "B2: FF2 einzeln getaktet, FF1 unberuehrt");

        idle; stim(8'hFF, 1);
        chk(s_done && s_qg && s_qb && !s_osc, "C1: Stimulus D 1 Takt vor Flanke: beide 1");
        stim(8'h00, 0); idle; stim(8'h00, 1);
        chk(s_osc && s_qb && stim_settle > 16'd60, "C2: D mit Flanke: Gatter schwingt, Verhalten 1");
        idle; stim(8'hFD, 1); w1p_clear; stim(8'h00, 0);
        chk(s_qg && !s_qb && !s_osc, "C3: 1->0 mit Flanke: Gatter alt, Verhalten neu");
        t(10); chk(mism_flag && mism_cnt == 32'd1 && sw[11], "C3: Abweichung einmal gezaehlt, auch nach CP-Ruecknahme");
        idle; su_win = 2; stim(8'hFD, 1); w1p_clear; stim(8'h00, 0);
        chk(s_su && s_qb && s_qg && mism_cnt == 0 && viol_cnt >= 1, "C4: Setup-Fenster 2: Policy haelt Q, passt zum Gatter");
        stim(8'hFE, 0);
        chk(!s_su && !s_qg && !s_qb, "C5: D 2 Takte vor Flanke: kein Setup-Fehler, Q=0");
        su_win = 0; ho_win = 2; stim(8'h01, 1);
        chk(s_ho && !s_qg && !s_qb, "C6: D 1 Takt nach Flanke: Hold-Fehler, Q bleibt 0");

        idle; jit_en = 1; ok = 1;
        for (i = 0; i < 10; i = i + 1) begin
            pins[3:2] = 2'b00; t(10); pins[3:2] = 2'b11; t(100);
            if (!st1 || q1g == q1n) ok = 0;
        end
        chk(ok && !osc_flag && settle_max > 16'd3 && settle_max < 16'd100, "D1: Jitter loest PRE/CLR-Loslassen auf");
        $display("     D1: laengste Aufloesung %0d Schritte", settle_max);
        ok = 1;
        for (i = 0; i < 10; i = i + 1) begin
            stim(8'h00, 0); stim(8'h00, 1); if (s_osc) ok = 0;
        end
        chk(ok, "D2: Jitter loest metastabile Erfassung auf");

        idle; pins[0] = 1; t(10); gate_run = 0; pins[1] = 1; t(20);
        chk(!q1g && !st1 && q1b, "E1: Gatter eingefroren, Verhalten laeuft");
        for (i = 0; i < 2; i = i + 1) begin gate_step = 1; t(1); gate_step = 0; t(3); end
        chk(q1g && q1n && !st1, "E2: 2 Einzelschritte: Q1=1, /Q1 noch 1");
        gate_step = 1; t(1); gate_step = 0; t(3);
        chk(st1 && !q1n && settle_last == 16'd3 && mism_cnt == 0, "E3: 3. Schritt: Ruhe, 3 Schritte gezaehlt");

        gate_run = 1; w1p_clear;
        chk(!viol_flag && !mism_flag && !osc_flag && viol_cnt == 0 && settle_max == 0, "F1: clear_cnt loescht Flags und Zaehler");
        soft_reset = 1; t(1); soft_reset = 0;
        chk(!sw[0] && !q1b && peff[1:0] == 2'b11, "F2: soft_reset: Q1=0, D1=CP1=1 liegen weiter an");
        t(20);
        chk(!q1g && !q1b && st1 && !mism_flag, "F3: soft_reset wirkt als CLR, keine Phantomflanke");

        // G: Gatterlaufzeit 4 Schritte (ab 0x1902): Zeiten, Stimulus-Fenster, Schwing-Grenze
        gate_dly = 4; gate_inert = 0; idle; t(100);
        chk(st1 && !q1g && q1n, "G1: Laufzeit 4: soft_reset bringt Q1=0 in Ruhe");
        pins[0] = 1; t(10); pins[1] = 1; t(40);
        chk(q1g && !q1n && settle_last == 16'd12, "G1: CP1 mit D1=1: Einschwingen 3 x 4 = 12 Schritte");
        idle; stim(8'hFC, 1); chk(s_qg && !s_osc, "G2: Transport, D 4 Takte vor Flanke: neu");
        idle; stim(8'hFD, 1); chk(s_osc, "G2: Transport, D 3 Takte vor Flanke: schwingt");
        idle; stim(8'h03, 1); chk(s_osc, "G2: Transport, D 3 Takte nach Flanke: schwingt");
        idle; stim(8'h04, 1); chk(!s_qg && !s_osc, "G2: Transport, D 4 Takte nach Flanke: alt");
        gate_inert = 1;
        idle; stim(8'h00, 1); chk(s_osc, "G3: Traegheit, D mit der Flanke: schwingt");
        idle; stim(8'hFF, 1); chk(s_qg && !s_osc, "G3: Traegheit, D 1 Takt vor Flanke: neu");
        idle; stim(8'h01, 1); chk(!s_qg && !s_osc, "G3: Traegheit, D 1 Takt nach Flanke: alt");
        gate_inert = 0; idle; w1p_clear;
        pins[3:2] = 2'b00; t(40); pins[3:2] = 2'b11; t(600);
        chk(!st1 && !sw[8] && !osc_flag, "G4: Laufzeit 4: nach 600 Schritten noch kein osc (Grenze 1024)");
        t(500); chk(sw[8] && osc_flag, "G4: nach 1100 Schritten osc");
        gate_dly = 0; idle;

        // P: Unruhe-Profil von FF1 (ab 0x1904), Laufzeit 1, ohne Jitter
        idle; stim(8'hF8, 0); stim(8'hF8, 1);
        chk(p_tg == {5'd1, 5'd1, 5'd1, 5'd0, 5'd1, 5'd1}, "P1: D->1 sauber: je 1 Wechsel G1 G2 G4 G5 G6, G3 keiner");
        chk(p_tin == 9'd10 && p_tout == 9'd12, "P1: Eingangslatch 2, Ausgangslatch 4 Takte nach der Flanke ruhig");
        chk(p_lo == 16'd2, "P1: G2 = 0 waehrend 2 unruhiger Schritte");
        stim(8'hF8, 0);
        chk(p_tg == {5'd1, 5'd1, 5'd1, 5'd1, 5'd0, 5'd1} && p_tout == 9'd12 && p_lo == 16'd0, "P2: D->0 sauber: G2 bleibt 1");
        stim(8'h00, 1);
        chk(s_osc && p_tg == {6{5'd31}}, "P3: Rennen ohne Jitter: alle Wechselzaehler saettigen bei 31");
        idle; stim(8'hF8, 0);
        chk(p_tg[29:20] == 10'd0 && p_tout == 9'd0, "P4: stim_arm setzt das Profil zurueck, Q bleibt 0: G5/G6 ohne Wechsel");
        gate_dly = 4; idle; stim(8'hF0, 0); stim(8'hF0, 1);
        chk(s_qg && p_tin == 9'd21 && p_tout == 9'd29, "P5: Laufzeit 4: Ausgangslatch 2 x 4 Takte nach dem Eingangslatch ruhig");
        gate_dly = 0; idle;

        $display("Summary: %0d/%0d passed (failed=%0d)", pass_cnt, pass_cnt + fail_cnt, fail_cnt);
        if (fail_cnt != 0) $fatal(1, "Simulation failed");
        $finish;
    end
endmodule
