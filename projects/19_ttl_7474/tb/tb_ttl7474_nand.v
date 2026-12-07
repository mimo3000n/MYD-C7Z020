`timescale 1ns / 1ps
// tb_ttl7474_nand.v - 6-NAND-Modell: Laufzeiten, PRE/CLR, Setup/Hold, Jitter
module tb_ttl7474_nand;
    reg clk = 0, rst_n = 0, step = 1, d = 0, cp = 0, pre_n = 1, clr_n = 1;
    reg jit_en = 0, inert = 0;
    reg [3:0] dly = 0;
    reg gd_en = 0;
    reg [23:0] gd = 0;
    reg [5:0] hold = 0;
    wire [5:0] g;
    wire q, q_n, stable;
    integer pass_cnt = 0, fail_cnt = 0, i, k, n, res_max, res_sum, ok;

    ttl7474_nand dut (.clk(clk), .rst_n(rst_n), .step(step), .hold(hold), .dly(dly), .inert(inert), .gd_en(gd_en), .gd(gd),
        .d(d), .cp(cp), .pre_n(pre_n), .clr_n(clr_n),
        .g(g), .q(q), .q_n(q_n), .stable(stable));

    always #5 clk = ~clk;
    // Jitter: jedes Gatter setzt mit p = 1/4 einen Schritt aus
    always @(negedge clk) hold <= jit_en ? ($random & $random) : 6'd0;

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
    // Ausgangslage: Q = qv, D = dv, CP = 0, alles stabil
    task start(input qv, input dv);
        begin
            rst_n = 0; d = qv; cp = 0; pre_n = 1; clr_n = 1; t(1); rst_n = 1; t(4);
            cp = 1; t(5); cp = 0; d = dv; t(5);
        end
    endtask
    // D wechselt auf dv, k Schritte vor CP-Flanke (k < 0: nach der Flanke)
    task race(input dv, input integer kk);
        begin
            if (kk > 0) begin d = dv; t(kk); cp = 1; end
            else if (kk == 0) begin d = dv; cp = 1; end
            else begin cp = 1; t(-kk); d = dv; end
            t(20);
        end
    endtask

    // wie start/race, aber mit Wartezeiten fuer lange Gatterlaufzeiten
    task start_n(input qv, input dv);
        begin
            rst_n = 0; d = qv; cp = 0; pre_n = 1; clr_n = 1; t(1); rst_n = 1; t(4);
            cp = 1; t(80); cp = 0; d = dv; t(80);
        end
    endtask
    task race_n(input dv, input integer kk);
        begin
            if (kk > 0) begin d = dv; t(kk); cp = 1; end
            else if (kk == 0) begin d = dv; cp = 1; end
            else begin cp = 1; t(-kk); d = dv; end
            t(300);
        end
    endtask

    initial begin
        t(2); rst_n = 1; t(2);
        chk(stable && !q && q_n, "A1: Ruhezustand stabil, Q=0");

        start(0, 1); cp = 1;
        t(1); chk(!q && q_n,  "A2: D=1, 1 Schritt nach CP: noch Q=0");
        t(1); chk(q && q_n,   "A2: Q nach 2 Schritten (t_PLH), /Q noch 1");
        t(1); chk(q && !q_n && stable, "A2: /Q nach 3 Schritten, stabil");
        start(1, 0); cp = 1;
        t(2); chk(q && q_n,   "A3: D=0, nach 2 Schritten erst /Q=1");
        t(1); chk(!q && q_n && stable, "A3: Q faellt nach 3 Schritten (t_PHL)");
        start(0, 1); cp = 1; t(5); d = 0; t(5); d = 1; t(5);
        chk(q && stable, "A4: D-Wechsel bei CP=1 gesperrt");
        cp = 0; d = 0; t(10);
        chk(q && stable, "A5: fallende CP-Flanke wirkungslos");
        start(1, 1); cp = 1; ok = 1;
        for (i = 0; i < 6; i = i + 1) begin t(1); if (!q || q_n) ok = 0; end
        chk(ok, "A6: Q=1, D=1, CP: kein Glitch auf /Q (G4 sperrt G3)");

        start(0, 0); pre_n = 0;
        t(1); chk(q && q_n,   "B1: PRE_n=0: Q nach 1 Schritt");
        t(1); chk(q && !q_n,  "B1: /Q nach 2 Schritten");
        pre_n = 1; t(10); chk(q && stable, "B1: Q bleibt nach PRE_n");
        clr_n = 0; t(1); chk(q && q_n, "B2: CLR_n=0: /Q nach 1 Schritt");
        t(1); chk(!q && q_n,  "B2: Q nach 2 Schritten");
        cp = 1; d = 1; t(10); chk(!q && stable, "B2: CLR_n sperrt die Taktflanke");
        cp = 0; clr_n = 1; t(10);
        pre_n = 0; clr_n = 0; t(5);
        chk(q && q_n && stable, "B3: PRE_n=CLR_n=0: Q = /Q = 1");
        clr_n = 1; t(5); pre_n = 1; t(10);
        chk(q && !q_n && stable, "B4: CLR_n zuerst los: PRE gewinnt, Q=1");
        pre_n = 0; clr_n = 0; t(5); pre_n = 1; t(5); clr_n = 1; t(10);
        chk(!q && q_n && stable, "B5: PRE_n zuerst los: CLR gewinnt, Q=0");
        pre_n = 0; clr_n = 0; t(5); pre_n = 1; clr_n = 1; t(200);
        chk(!stable, "B6: gleichzeitig los, ohne Jitter: schwingt");

        start(0, 0); race(1, 1);  chk(q && stable,  "C1: 0->1 1 Schritt vor CP: erfasst");
        start(0, 0); race(1, 0);  chk(!stable,      "C2: 0->1 mit CP: schwingt");
        start(0, 0); race(1, -1); chk(!q && stable, "C3: 0->1 nach CP: Hold 0, alt");
        start(1, 1); race(0, 2);  chk(!q && stable, "C4: 1->0 2 Schritte vor CP: erfasst");
        start(1, 1); race(0, 1);  chk(!stable,      "C5: 1->0 1 Schritt vor CP: schwingt");
        start(1, 1); race(0, 0);  chk(q && stable,  "C6: 1->0 mit CP: alt");

        jit_en = 1; ok = 1; res_max = 0; res_sum = 0;
        for (i = 0; i < 50; i = i + 1) begin
            pre_n = 0; clr_n = 0; t(5); pre_n = 1; clr_n = 1;
            n = 0; t(1); while (!stable && n < 1000) begin t(1); n = n + 1; end
            t(3); if (!stable || q == q_n) ok = 0;
            if (n > res_max) res_max = n; res_sum = res_sum + n;
        end
        chk(ok, "D1: mit Jitter loest das Loslassen immer auf");
        $display("     D1: 50 Versuche, Aufloesung im Mittel %0.2f, max %0d Schritte",
                 res_sum / 50.0, res_max);
        ok = 1;
        for (i = 0; i < 20; i = i + 1) begin
            jit_en = 0; start(0, 0); jit_en = 1; race(1, 0); t(100);
            if (!stable || q == q_n) ok = 0;
        end
        chk(ok, "D2: metastabile Erfassung loest mit Jitter auf");
        jit_en = 0;

        start(0, 1); step = 0; cp = 1; t(10);
        chk(!q && !stable, "E1: step=0 friert die Gatter ein");
        step = 1; t(5); chk(q && stable, "E1: step=1 laeuft weiter");

        // F: Gatterlaufzeit 4 Schritte, Transport (inert=0) und Traegheit (inert=1), ab 0x1902
        dly = 4;
        for (k = 0; k < 2; k = k + 1) begin
            inert = k;
            start_n(0, 1); cp = 1;
            t(7); chk(!q, "F1: t_PLH: Q nach 7 Schritten noch 0");
            t(1); chk(q,  "F1: t_PLH = 2 x 4 Schritte");
            t(3); chk(q_n, "F1: /Q nach 11 Schritten noch 1");
            t(1); chk(!q_n && stable, "F1: /Q nach 12 Schritten 0, stabil");
            start_n(1, 0); cp = 1;
            t(11); chk(q, "F2: t_PHL: Q nach 11 Schritten noch 1");
            t(1); chk(!q && stable, "F2: t_PHL = 3 x 4 Schritte");
        end
        inert = 0; start_n(0, 1); cp = 1; t(2); cp = 0; t(300);
        chk(!stable, "F3: Transport: 2-Schritt-Puls auf CP faengt den Latch (schwingt)");
        inert = 1; start_n(0, 1); cp = 1; t(2); cp = 0; t(300);
        chk(!q && stable, "F4: Traegheit: 2-Schritt-Puls auf CP wird verschluckt");
        inert = 1; pre_n = 0; clr_n = 0; t(40); pre_n = 1; clr_n = 1; t(300);
        chk(!stable, "F5: Traegheit: PRE+CLR gleichzeitig los schwingt weiter (symmetrisch)");
        // Rennfenster D->1: Transport 2n-1 Schritte breit, Traegheit nur ein Schritt
        ok = 1;
        for (i = -3; i <= 3; i = i + 1) begin
            inert = 0; start_n(0, 0); race_n(1, i); if (stable) ok = 0;
        end
        chk(ok, "F6: Transport: D->1 von -3 bis +3 Schritte schwingt");
        ok = 1;
        for (i = -3; i <= 3; i = i + 1) begin
            inert = 1; start_n(0, 0); race_n(1, i);
            if ((i == 0) == stable) ok = 0;
        end
        chk(ok, "F7: Traegheit: nur D->1 genau mit der Flanke schwingt");
        inert = 0; start_n(0, 1); cp = 1; t(80);
        dly = 1; t(3); chk(q && stable, "F8: Wechsel der Laufzeit in Ruhe aendert nichts");
        dly = 0; inert = 0;

        // H: Laufzeit je Gatter und Flanke (gd_en, ab 0x1903), Transport und Traegheit
        gd_en = 1;
        for (k = 0; k < 2; k = k + 1) begin
            inert = k;
            gd = 24'h000000;                       // alle 1/1 = altes Modell
            start(0, 1); cp = 1;
            t(1); chk(!q, "H1: alle 1/1: Q nach 1 Schritt noch 0");
            t(1); chk(q, "H1: alle 1/1: t_PLH = 2");
            start(1, 0); cp = 1;
            t(2); chk(q, "H1: alle 1/1: Q nach 2 Schritten noch 1");
            t(1); chk(!q, "H1: alle 1/1: t_PHL = 3");
            gd = 24'h555555;                       // alle 2/2 = gemeinsame Laufzeit 2
            start_n(0, 1); cp = 1;
            t(3); chk(!q, "H2: alle 2/2: Q nach 3 Schritten noch 0");
            t(1); chk(q, "H2: alle 2/2: t_PLH = 4");
            start_n(1, 0); cp = 1;
            t(5); chk(q, "H2: alle 2/2: Q nach 5 Schritten noch 1");
            t(1); chk(!q, "H2: alle 2/2: t_PHL = 6");
            gd = 24'h020000;                       // G5 (Q) steigt in 3, faellt in 1 Schritt
            start_n(0, 1); cp = 1;
            t(3); chk(!q, "H3: G5 steigend 3: Q nach 3 Schritten noch 0");
            t(1); chk(q, "H3: G5 steigend 3: t_PLH = 1 + 3");
            start_n(1, 0); cp = 1;
            t(2); chk(q, "H3: G5 steigend 3: Q nach 2 Schritten noch 1");
            t(1); chk(!q, "H3: t_PHL bleibt 3");
            gd = 24'h080000;                       // G5 faellt in 3 Schritten
            start_n(0, 1); cp = 1;
            t(1); chk(!q, "H4: G5 fallend 3: Q nach 1 Schritt noch 0");
            t(1); chk(q, "H4: t_PLH bleibt 2");
            start_n(1, 0); cp = 1;
            t(4); chk(q, "H4: G5 fallend 3: Q nach 4 Schritten noch 1");
            t(1); chk(!q, "H4: G5 fallend 3: t_PHL = 2 + 3");
        end
        // Transport, G2 steigt in 1, faellt in 4: ein 2-Schritt-Puls 1 -> 0 am G2-Eingang
        // (CP-Puls) wird verschluckt, G2 bleibt 1, Q bleibt 0
        inert = 0; gd = 24'h0000C0; start_n(0, 1); cp = 1; t(2); cp = 0; t(60);
        chk(!q && stable, "H5: Transport, G2 fallend 4: 2-Schritt-CP-Puls verschluckt");
        gd = 24'h000000; start_n(0, 1); cp = 1; t(2); cp = 0; t(60);
        chk(q && stable, "H5: Gegenprobe alle 1/1: 2-Schritt-CP-Puls schaltet Q");
        gd_en = 0; gd = 0; inert = 0;

        $display("Summary: %0d/%0d passed (failed=%0d)", pass_cnt, pass_cnt + fail_cnt, fail_cnt);
        if (fail_cnt != 0) $fatal(1, "Simulation failed");
        $finish;
    end
endmodule
