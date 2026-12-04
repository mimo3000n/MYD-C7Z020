`timescale 1ns / 1ps
// tb_cdc_ringosc.v - Kern-Testbench (SIM_MODE: Torzeit 20 us, 1 ms = 1 us)
// dut  : Pfad B um 50 ps verzoegert -> Uneinigkeiten, dt-Schaetzung muss ~50 ps treffen
// dut0 : ohne Versatz -> Gegenprobe, dis_cnt muss 0 bleiben
// F    : BTI-Test (0x2003): REF-Ring 5 % langsamer, Messtore, DC-Stress, Burst
module tb_cdc_ringosc;
    reg clk = 1'b0, rst_n = 1'b0;
    reg ro_en = 1'b0, one_ff = 1'b0, clear = 1'b0, win_start = 1'b0, rng_en = 1'b0, log_lvl = 1'b0;
    reg [4:0]  div_k = 5'd3;
    reg [3:0]  rng_exp = 4'd4;
    reg [15:0] win_ms = 16'd50;
    reg dut_dc = 1'b0, ref_burst = 1'b0, ref_cont = 1'b0, heat_on = 1'b0;
    reg [3:0]  meas_exp = 4'd0;
    wire [31:0] ref_cnt, s_dut, s_ref, s_seq, gate_cnt;
    wire meas_now;
    integer f_ac, r_ac, sq0, g0, nm, n_bad, mx_off;
    wire [31:0] freq_cnt, cdc_cnt, dis_cnt, rng_data, rng_cnt, rng_raw, cdc0, dis0;
    wire freq_valid, win_busy, win_done, sync_lvl;
    wire [15:0] status_word;
    integer pass_cnt = 0, fail_cnt = 0;
    integer n_ro, n_async, exp_cnt, dt_ps, ones, i, c0;
    reg [31:0] snap;

    always #5 clk = ~clk;

    cdc_ringosc_core #(.SIM_MODE(1), .SIM_SKEW_PS(50), .SIM_REF_PPM(50000)) dut (
        .clk(clk), .rst_n(rst_n), .ro_en(ro_en), .one_ff(one_ff), .div_k(div_k), .clear(clear),
        .win_start(win_start), .win_ms(win_ms), .rng_en(rng_en), .rng_exp(rng_exp), .log_lvl(log_lvl),
        .freq_cnt(freq_cnt), .freq_valid(freq_valid), .cdc_cnt(cdc_cnt), .dis_cnt(dis_cnt),
        .win_busy(win_busy), .win_done(win_done), .sync_lvl(sync_lvl), .rng_data(rng_data),
        .rng_cnt(rng_cnt), .rng_raw(rng_raw),
        .dut_dc(dut_dc), .ref_burst(ref_burst), .ref_cont(ref_cont), .meas_exp(meas_exp), .heat_on(heat_on),
        .ref_cnt(ref_cnt), .s_dut(s_dut), .s_ref(s_ref), .s_seq(s_seq), .gate_cnt(gate_cnt),
        .meas_now(meas_now), .status_word(status_word));

    cdc_ringosc_core #(.SIM_MODE(1), .SIM_SKEW_PS(0)) dut0 (
        .clk(clk), .rst_n(rst_n), .ro_en(ro_en), .one_ff(one_ff), .div_k(div_k), .clear(clear),
        .win_start(win_start), .win_ms(win_ms), .rng_en(1'b0), .rng_exp(rng_exp), .log_lvl(1'b0),
        .freq_cnt(), .freq_valid(), .cdc_cnt(cdc0), .dis_cnt(dis0), .win_busy(), .win_done(),
        .sync_lvl(), .rng_data(), .rng_cnt(), .rng_raw(),
        .dut_dc(1'b0), .ref_burst(1'b0), .ref_cont(1'b0), .meas_exp(4'd0), .heat_on(1'b0),
        .ref_cnt(), .s_dut(), .s_ref(), .s_seq(), .gate_cnt(), .meas_now(), .status_word());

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

        // F: BTI-Test - zweiter Ring, Messtore, DC-Stress, Burst
        check_cond(ref_cnt == 0 && !dut.en_ref_r, "F1: REF ohne Freigabe steht (ref_cnt = 0)");
        ro_en = 1'b1; ref_cont = 1'b1; meas_exp = 4'd0;
        wait_gate; wait_gate; wait_gate;
        f_ac = freq_cnt; r_ac = ref_cnt;
        $display("     AC: DUT=%0d REF=%0d (REF 5 %% langsamer), s_dut=%0d s_ref=%0d", f_ac, r_ac, s_dut, s_ref);
        check_cond(r_ac < f_ac && r_ac * 100 > f_ac * 88, "F2: REF zaehlt, ~5 % langsamer als DUT");
        check_cond(s_dut == freq_cnt && s_ref == ref_cnt, "F3: meas_exp = 0: jede Torzeit ist Messtor");
        sq0 = s_seq; g0 = gate_cnt; wait_gate; wait_gate;
        check_cond(s_seq == sq0 + 2 && gate_cnt == g0 + 2, "F4: s_seq und gate_cnt zaehlen je Torzeit");
        // Messtor alle 4 Torzeiten
        meas_exp = 4'd2;
        wait_gate; while (!meas_now) wait_gate;
        sq0 = s_seq; nm = 0;
        for (i = 0; i < 8; i = i + 1) begin wait_gate; if (meas_now) nm = nm + 1; end
        check_cond(s_seq == sq0 + 2 && nm == 2, "F5: meas_exp = 2: 2 Messtore in 8 Torzeiten");
        check_cond((gate_cnt & 3) == 0 || !meas_now, "F6: Messtor faellt auf gate_cnt mod 4 = 0");
        // Burst: REF nur im Messtor, DC-Stress: DUT nur im Messtor
        ref_cont = 1'b0; ref_burst = 1'b1; dut_dc = 1'b1;
        wait_gate; while (!meas_now) wait_gate;
        n_bad = 0; mx_off = 0;
        for (i = 0; i < 8; i = i + 1) begin
            wait_gate;
            // Torzeit, die eben endete, war Messtor genau dann, wenn s_seq gerade weitergezaehlt hat
            if (s_seq != sq0) begin
                sq0 = s_seq;
                if (absd(s_dut, f_ac) > 3 || absd(s_ref, r_ac) > 3) n_bad = n_bad + 1;
            end else begin
                if (freq_cnt > mx_off) mx_off = freq_cnt;
                if (ref_cnt  > mx_off) mx_off = ref_cnt;
            end
        end
        $display("     DC/Burst: s_dut=%0d s_ref=%0d (AC %0d/%0d), ausserhalb max %0d", s_dut, s_ref, f_ac, r_ac, mx_off);
        check_cond(n_bad == 0, "F7: Messtor zaehlt volle Torzeit (+-3 zu AC, keine Teilzeit)");
        check_cond(mx_off <= 1, "F8: ausserhalb der Messtore stehen beide Ringe (<= 1 Rest)");
        check_cond(status_word[8] && status_word[9] && !status_word[10], "F9: Statuswort dut_dc, ref_burst");
        heat_on = 1'b1; #1;
        check_cond(status_word[11], "F10: Statuswort heat_on");
        dut_dc = 1'b0; ref_burst = 1'b0; heat_on = 1'b0; ro_en = 1'b0;

        $display("Summary: %0d/%0d passed (failed=%0d)", pass_cnt, pass_cnt + fail_cnt, fail_cnt);
        $finish;
    end

    initial begin #20_000_000; $display("FAIL: Timeout"); $display("Summary: 0/1 passed (failed=1)"); $finish; end
endmodule
