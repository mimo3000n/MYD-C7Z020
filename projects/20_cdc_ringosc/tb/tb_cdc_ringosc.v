`timescale 1ns / 1ps
// tb_cdc_ringosc.v - Kern-Testbench (SIM_MODE: Torzeit 20 us, 1 ms = 1 us)
// dut  : Pfad B um 50 ps verzoegert -> Uneinigkeiten, dt-Schaetzung muss ~50 ps treffen
// dut0 : ohne Versatz -> Gegenprobe, dis_cnt muss 0 bleiben
module tb_cdc_ringosc;
    reg clk = 1'b0, rst_n = 1'b0;
    reg ro_en = 1'b0, one_ff = 1'b0, clear = 1'b0, win_start = 1'b0, rng_en = 1'b0, log_lvl = 1'b0;
    reg [4:0]  div_k = 5'd3;
    reg [3:0]  rng_exp = 4'd4;
    reg [15:0] win_ms = 16'd50;
    wire [31:0] freq_cnt, cdc_cnt, dis_cnt, rng_data, rng_cnt, rng_raw, cdc0, dis0;
    wire freq_valid, win_busy, win_done, sync_lvl;
    wire [15:0] status_word;
    integer pass_cnt = 0, fail_cnt = 0;
    integer n_ro, n_async, exp_cnt, dt_ps, ones, i, c0;
    reg [31:0] snap;

    always #5 clk = ~clk;

    cdc_ringosc_core #(.SIM_MODE(1), .SIM_SKEW_PS(50)) dut (
        .clk(clk), .rst_n(rst_n), .ro_en(ro_en), .one_ff(one_ff), .div_k(div_k), .clear(clear),
        .win_start(win_start), .win_ms(win_ms), .rng_en(rng_en), .rng_exp(rng_exp), .log_lvl(log_lvl),
        .freq_cnt(freq_cnt), .freq_valid(freq_valid), .cdc_cnt(cdc_cnt), .dis_cnt(dis_cnt),
        .win_busy(win_busy), .win_done(win_done), .sync_lvl(sync_lvl), .rng_data(rng_data),
        .rng_cnt(rng_cnt), .rng_raw(rng_raw), .status_word(status_word));

    cdc_ringosc_core #(.SIM_MODE(1), .SIM_SKEW_PS(0)) dut0 (
        .clk(clk), .rst_n(rst_n), .ro_en(ro_en), .one_ff(one_ff), .div_k(div_k), .clear(clear),
        .win_start(win_start), .win_ms(win_ms), .rng_en(1'b0), .rng_exp(rng_exp), .log_lvl(1'b0),
        .freq_cnt(), .freq_valid(), .cdc_cnt(cdc0), .dis_cnt(dis0), .win_busy(), .win_done(),
        .sync_lvl(), .rng_data(), .rng_cnt(), .rng_raw(), .status_word());

    // Referenz: Flanken direkt am Ring bzw. an async_q zaehlen
    reg count_ro = 1'b0, count_async = 1'b0;
    always @(posedge dut.ro_clk) if (count_ro) n_ro = n_ro + 1;
    always @(dut.async_q) if (count_async) n_async = n_async + 1;

    task check_cond(input cond, input [8*72-1:0] msg);
        begin
            if (cond) begin pass_cnt = pass_cnt + 1; $display("PASS: %0s", msg); end
            else begin fail_cnt = fail_cnt + 1; $display("FAIL @ %0t ns: %0s", $time, msg); end
        end
    endtask

    // W1P-Pulse (Tasks greifen direkt auf die Signale zu; inout wuerde erst am Ende zurueckkopieren)
    task pulse_start; begin @(negedge clk) win_start = 1'b1; @(negedge clk) win_start = 1'b0; end endtask
    task pulse_clear; begin @(negedge clk) clear = 1'b1; @(negedge clk) clear = 1'b0; end endtask

    task wait_gate; // auf das Ende der naechsten Torzeit warten
        begin @(posedge clk); wait (dut.gate == 27'd1999); @(posedge clk); #1; end
    endtask

    task run_window; // Fenster starten, async-Flanken als Referenz zaehlen
        begin
            n_async = 0;
            pulse_start;
            count_async = 1'b1;
            wait (!win_busy);
            count_async = 1'b0;
            #1;
        end
    endtask

    function integer absd(input integer a, input integer b);
        absd = (a > b) ? a - b : b - a;
    endfunction

    initial begin
        repeat (5) @(posedge clk);
        rst_n = 1'b1;

        // A: Frequenzzaehler
        wait_gate; wait_gate;
        check_cond(freq_valid && freq_cnt == 0, "A1: Ring aus -> Frequenz 0");
        check_cond(status_word[0] == 1'b0, "A2: Statuswort ro_en = 0");
        ro_en = 1'b1;
        wait_gate;
        n_ro = 0; count_ro = 1'b1; wait_gate; count_ro = 1'b0;
        wait_gate;
        exp_cnt = n_ro / 16;
        $display("     Ring: %0d Flanken in 20 us (%0d kHz), freq_cnt=%0d (erwartet %0d)",
                 n_ro, n_ro / 20, freq_cnt, exp_cnt);
        check_cond(n_ro > 1000 && n_ro < 2000, "A3: Ringmodell schwingt im erwarteten Bereich");
        check_cond(absd(freq_cnt, exp_cnt) <= 2, "A4: freq_cnt = Ringflanken / 16 (+-2)");
        check_cond(status_word[0] && status_word[4], "A5: Statuswort ro_en und freq_valid");

        // B: Messfenster, 2 FF und 1 FF
        div_k = 5'd3; win_ms = 16'd50;
        run_window;
        $display("     k=3, 2 FF: cdc_cnt=%0d, Referenz %0d", cdc_cnt, n_async);
        check_cond(n_async > 300, "B1: async = ro/16 toggelt im Fenster");
        check_cond(absd(cdc_cnt, n_async) <= 2, "B2: cdc_cnt = Referenzflanken (2 FF, +-2)");
        check_cond(win_done && !win_busy && !status_word[2] && status_word[7], "B3: Fenster beendet, win_done");
        snap = cdc_cnt; repeat (300) @(posedge clk);
        check_cond(cdc_cnt == snap, "B4: Zaehler nach dem Fenster eingefroren");
        one_ff = 1'b1;
        run_window;
        check_cond(absd(cdc_cnt, n_async) <= 2 && status_word[3], "B5: 1 FF zaehlt ebenso, Statusbit one_ff");
        one_ff = 1'b0;
        win_ms = 16'd0; run_window;
        check_cond(n_async >= 5 && n_async <= 13, "B6: win_ms = 0 wirkt wie 1 ms (~9 Flanken)");

        // C: Abtastfenster dt aus Uneinigkeiten
        div_k = 5'd0; win_ms = 16'd300;
        run_window;
        dt_ps = (cdc_cnt > 0) ? (dis_cnt * 10000) / cdc_cnt : 0;
        $display("     k=0: Flanken=%0d, Uneinigkeiten=%0d, dt=%0d ps (Versatz 50 ps), Gegenprobe dis=%0d",
                 cdc_cnt, dis_cnt, dt_ps, dis0);
        check_cond(cdc_cnt > 15000, "C1: genug Flanken fuer die Statistik");
        check_cond(dt_ps >= 30 && dt_ps <= 75, "C2: dt-Schaetzung trifft 50 ps (30..75)");
        check_cond(dis0 == 0 && absd(cdc0, cdc_cnt) <= 2, "C3: Gegenprobe ohne Versatz: 0 Uneinigkeiten");

        // D: RNG
        div_k = 5'd10;
        rng_en = 1'b1; rng_exp = 4'd4;
        repeat (20000) @(posedge clk);
        ones = 0; for (i = 0; i < 32; i = i + 1) ones = ones + rng_data[i];
        $display("     RNG: raw=%0d bits=%0d data=%08h (%0d Einsen)", rng_raw, rng_cnt, rng_data, ones);
        check_cond(rng_raw >= 1240 && rng_raw <= 1260, "D1: ein Rohbit alle 16 Takte");
        check_cond(rng_cnt > 150 && rng_cnt * 10 < rng_raw * 5, "D2: Von-Neumann-Ausbeute plausibel (< 50 %)");
        check_cond(ones >= 6 && ones <= 26, "D3: RNG-Wort nicht konstant");
        check_cond(status_word[6], "D4: Statuswort rng_en");
        rng_en = 1'b0; snap = rng_cnt; repeat (500) @(posedge clk);
        check_cond(rng_cnt == snap, "D5: rng_en = 0 haelt den Generator an");

        // E: clear, log_lvl, Ring aus
        pulse_clear;
        check_cond(cdc_cnt == 0 && dis_cnt == 0 && rng_cnt == 0 && !win_done, "E1: clear loescht Zaehler und RNG");
        log_lvl = 1'b0; c0 = 0;
        for (i = 0; i < 400; i = i + 1) begin @(posedge clk); if (status_word[1]) c0 = c0 + 1; end
        check_cond(c0 == 0, "E2: ohne log_lvl bleibt Bit 1 des Statusworts 0");
        log_lvl = 1'b1; div_k = 5'd3; c0 = 0;
        for (i = 0; i < 400; i = i + 1) begin @(posedge clk); if (status_word[1]) c0 = c0 + 1; end
        check_cond(c0 > 50 && c0 < 350, "E3: mit log_lvl folgt Bit 1 dem Pegel");
        ro_en = 1'b0; wait_gate; wait_gate;
        check_cond(freq_cnt == 0, "E4: Ring wieder aus -> Frequenz 0");

        $display("Summary: %0d/%0d passed (failed=%0d)", pass_cnt, pass_cnt + fail_cnt, fail_cnt);
        $finish;
    end

    initial begin #20_000_000; $display("FAIL: Timeout"); $display("Summary: 0/1 passed (failed=1)"); $finish; end
endmodule
