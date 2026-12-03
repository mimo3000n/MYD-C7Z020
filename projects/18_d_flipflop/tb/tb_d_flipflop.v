`timescale 1ns / 1ps

module tb_d_flipflop;
    reg         clk;
    reg         rst_n;
    reg         soft_reset;
    reg         clear_cnt;
    reg         step_clk;
    reg         bounce_trig;
    reg  [1:0]  mode;
    reg  [1:0]  viol_policy;
    reg         async_rst_sel;
    reg         ce_en;
    reg         d_in;
    reg         en_in;
    reg         rst_in;
    reg         bounce_target;
    reg  [3:0]  setup_win;
    reg  [3:0]  hold_win;
    reg         stim_arm = 1'b0;
    reg  [7:0]  stim_offset = 8'd0;
    reg         stim_d = 1'b0;

    wire        q;
    wire        q_n;
    wire        master_q;
    wire        slave_q;
    wire        viol_flag;
    wire        cdc_flag;
    wire        changed;
    wire [31:0] viol_cnt;
    wire [31:0] cdc_cnt;
    wire [31:0] change_cnt;
    wire [15:0] status_word;
    wire        stim_busy, stim_done, stim_su, stim_ho, stim_q;

    reg  [15:0] event_seq;
    wire        evt_wr_en;
    wire [31:0] evt_wr_data;
    wire [31:0] evt_time_now;
    wire [31:0] evt_head_ts;
    wire [31:0] evt_head_data;
    wire [6:0]  evt_count;
    wire        evt_overflow;
    wire [15:0] evt_dropped;
    reg         evt_pop_en;
    reg         evt_clr_log;

    integer pass_cnt = 0;
    integer fail_cnt = 0;

    d_flipflop_core #(.SIM_MODE(1)) u_core (
        .clk(clk),
        .rst_n(rst_n),
        .soft_reset(soft_reset),
        .clear_cnt(clear_cnt),
        .step_clk(step_clk),
        .bounce_trig(bounce_trig),
        .mode(mode),
        .viol_policy(viol_policy),
        .async_rst_sel(async_rst_sel),
        .ce_en(ce_en),
        .d_in(d_in),
        .en_in(en_in),
        .rst_in(rst_in),
        .bounce_target(bounce_target),
        .setup_win(setup_win),
        .hold_win(hold_win),
        .q(q),
        .q_n(q_n),
        .master_q(master_q),
        .slave_q(slave_q),
        .viol_flag(viol_flag),
        .cdc_flag(cdc_flag),
        .changed(changed),
        .viol_cnt(viol_cnt),
        .cdc_cnt(cdc_cnt),
        .change_cnt(change_cnt),
        .status_word(status_word),
        .stim_arm(stim_arm), .stim_offset(stim_offset), .stim_d(stim_d),
        .stim_busy(stim_busy), .stim_done(stim_done), .stim_su(stim_su),
        .stim_ho(stim_ho), .stim_q(stim_q)
    );

    evt_detect u_evt_detect (
        .clk(clk),
        .rst_n(rst_n),
        .arm_in(rst_n && !soft_reset),
        .status_16(status_word),
        .event_seq(event_seq),
        .wr_en(evt_wr_en),
        .wr_data(evt_wr_data)
    );

    evt_log #(
        .TS_W(32),
        .DATA_W(32),
        .DEPTH(64),
        .DROP_W(16),
        .ASYNC_RST(0)
    ) u_evt_log (
        .clk(clk),
        .rst_n(rst_n && !soft_reset),
        .wr_en(evt_wr_en),
        .wr_data(evt_wr_data),
        .pop_en(evt_pop_en),
        .clr_log(evt_clr_log),
        .time_now(evt_time_now),
        .head_ts(evt_head_ts),
        .head_data(evt_head_data),
        .count(evt_count),
        .overflow(evt_overflow),
        .dropped_cnt(evt_dropped)
    );

    always #5 clk = ~clk;

    always @(posedge clk) begin
        if (!rst_n) begin
            event_seq <= 16'd0;
        end else if (evt_wr_en) begin
            event_seq <= event_seq + 16'd1;
        end
    end

    task check_cond;
        input          cond;
        input [1023:0] msg;
        begin
            if (cond) begin
                pass_cnt = pass_cnt + 1;
            end else begin
                fail_cnt = fail_cnt + 1;
                $display("FAIL @ %0t ns: %0s", $time, msg);
            end
        end
    endtask

    task tick;
        input integer n;
        integer k;
        begin
            for (k = 0; k < n; k = k + 1) begin
                @(posedge clk);
                #1;
            end
        end
    endtask

    task pulse_clear;
        begin
            clear_cnt = 1'b1;
            tick(1);
            clear_cnt = 1'b0;
            tick(1);
        end
    endtask

    task edge_clk;  // CLK 0 -> 1 ueber en_in (2 Takte Synchronisierer)
        begin en_in = 1'b0; tick(4); en_in = 1'b1; tick(4); end
    endtask

    integer v0, c0, k, bad;

    // Event-Monitor: ein Event ist eine Verletzung/CDC-Aenderung, wenn sein Toggle-Bit
    // vom vorherigen Event abweicht (genau so wertet das Backend aus)
    reg [1:0] ev_tgl_prev = 2'b00;
    integer   ev_vhit = 0, ev_chit = 0, e0, e1;
    reg [1:0] t0;
    always @(posedge clk) if (evt_wr_en) begin
        if (evt_wr_data[9]  != ev_tgl_prev[0]) ev_vhit = ev_vhit + 1;
        if (evt_wr_data[10] != ev_tgl_prev[1]) ev_chit = ev_chit + 1;
        ev_tgl_prev <= evt_wr_data[10:9];
    end

    task run_stim;  // ein Stimulus: D -> dval, Abstand off = t_D - t_Flanke
        input integer off;
        input         dval;
        begin
            stim_offset = off[7:0]; stim_d = dval; stim_arm = 1'b1; tick(1); stim_arm = 1'b0;
            tick(2); while (stim_busy) tick(1); tick(1);
        end
    endtask

    task run_stim_bounce;  // wie run_stim, aber Prellen startet 20 Takte nach arm (laeuft ueber die Flanke)
        input integer off;
        input         dval;
        input         tgt;
        begin
            bounce_target = tgt;
            stim_offset = off[7:0]; stim_d = dval; stim_arm = 1'b1; tick(1); stim_arm = 1'b0;
            tick(19); bounce_trig = 1'b1; tick(1); bounce_trig = 1'b0;
            while (stim_busy) tick(1); tick(1);
            while (u_core.bounce_active) tick(1);
            bounce_target = 1'b0; tick(2);
        end
    endtask

    initial begin
        clk = 0; rst_n = 0; soft_reset = 0; clear_cnt = 0; step_clk = 0;
        bounce_trig = 0; mode = 0; viol_policy = 0; async_rst_sel = 0;
        ce_en = 0; d_in = 0; en_in = 0; rst_in = 0; bounce_target = 0;
        setup_win = 0; hold_win = 0; evt_pop_en = 0; evt_clr_log = 0;
        tick(3); rst_n = 1; tick(4);
        check_cond(q === 1'b0 && q_n === 1'b1, "R: Reset Q=0, /Q=1");

        // Modus 0: D-Latch
        en_in = 1; d_in = 1; tick(4);
        check_cond(q === 1'b1, "L1: D-Latch transparent bei EN=1");
        en_in = 0; tick(3); d_in = 0; tick(4);
        check_cond(q === 1'b1, "L2: D-Latch haelt bei EN=0");
        bounce_trig = 1; tick(1); bounce_trig = 0; tick(40);
        check_cond(change_cnt >= 2, "L3: Prell-Burst toggelt Q");

        // Modus 2: FDRE nur an der Flanke
        pulse_clear(); mode = 2; en_in = 0; d_in = 0; tick(4);
        soft_reset = 1; tick(1); soft_reset = 0; tick(2);
        ce_en = 0; d_in = 1; tick(6);
        check_cond(q === 1'b0, "A1: M2 CE=0, CLK=0: Q bleibt 0");
        ce_en = 1; tick(6);
        check_cond(q === 1'b0, "A2: M2 CE=1, ohne Flanke: Q bleibt 0");
        en_in = 1; tick(4);
        check_cond(q === 1'b1, "A3: M2 Flanke uebernimmt D=1");
        d_in = 0; tick(8);
        check_cond(q === 1'b1, "D1: M2 CLK=1 konstant, D->0: Q haelt (kein Latch)");
        ce_en = 0; rst_in = 1; tick(6);
        check_cond(q === 1'b1, "R1: M2 sync R wartet auf Flanke");
        edge_clk();
        check_cond(q === 1'b0, "R2: M2 R wirkt an Flanke auch bei CE=0");
        rst_in = 0; ce_en = 1; tick(4);

        // Modus 1: Master-Slave + Single-Step
        mode = 1; en_in = 0; tick(4); d_in = 1; tick(4);
        check_cond(master_q === 1'b1 && q === 1'b0, "S1: M1 Master folgt D bei CLK=0, Q haelt");
        step_clk = 1; tick(1); step_clk = 0; tick(2);
        check_cond(slave_q === 1'b1 && q === 1'b1, "S2: M1 Single-Step: Slave = Q = 1");
        en_in = 1; tick(4); d_in = 0; tick(6);
        check_cond(master_q === 1'b1 && q === 1'b1, "S3: M1 CLK=1: Master gesperrt, Q haelt");

        // Setup/Hold (Modus 2, CE=1): nur an der Flanke, einmal pro Flanke
        mode = 2; ce_en = 1; en_in = 0; d_in = 0; setup_win = 4; hold_win = 4;
        viol_policy = 0; tick(30); edge_clk(); en_in = 0; tick(10);
        check_cond(q === 1'b0, "V0: Q=0 nach sauberer Flanke"); v0 = viol_cnt;
        d_in = 1; tick(10); d_in = 0; tick(10);
        check_cond(viol_cnt == v0, "V1: D-Wechsel ohne Flanke: keine Verletzung");
        tick(20); v0 = viol_cnt; d_in = 1; tick(2); en_in = 1; tick(20);
        check_cond(viol_cnt == v0 + 1, "W1: D 2 Takte vor Flanke: genau 1 Setup-Verletzung");
        check_cond(q === 1'b0 && viol_flag === 1'b1, "W2: Policy 0 haelt alten Wert Q=0");
        en_in = 0; tick(20); v0 = viol_cnt;
        en_in = 1; tick(20);
        check_cond(viol_cnt == v0 && q === 1'b1, "W3: D stabil: keine Verletzung, Q=D");
        en_in = 0; tick(20); viol_policy = 2; d_in = 0; tick(30); v0 = viol_cnt;
        en_in = 1; tick(2); d_in = 1; tick(20);
        check_cond(viol_cnt == v0 + 1 && q === 1'b1, "H1: D 2 Takte nach Flanke: 1 Hold-Verletzung, Policy 2 -> Q=1");
        en_in = 0; tick(20); setup_win = 0; hold_win = 0; viol_policy = 0;
        d_in = 0; tick(2); en_in = 1; tick(10);
        check_cond(q === 1'b0, "W4: Fenster 0: knappe Aenderung wird uebernommen");

        // Modus 3: FDCE async vs. FDRE sync
        en_in = 0; d_in = 1; mode = 3; async_rst_sel = 1; tick(4); edge_clk();
        check_cond(q === 1'b1, "C0: M3 Flanke laedt Q=1");
        c0 = change_cnt; rst_in = 1; tick(5);
        check_cond(q === 1'b0, "C1: M3 async CLR loescht Q ohne Flanke");
        check_cond(change_cnt == c0 + 1, "C1b: Zaehler bleiben, Loeschung wird gezaehlt");
        rst_in = 0; tick(5); edge_clk();
        check_cond(q === 1'b1, "C2: nach CLR-Ende laedt die naechste Flanke wieder (kein Haenger)");
        async_rst_sel = 0; tick(2); rst_in = 1; en_in = 0; tick(6);
        check_cond(q === 1'b1, "C3: M3 sync R ohne Flanke: Q haelt");
        en_in = 1; tick(4);
        check_cond(q === 1'b0, "C4: M3 sync R an der Flanke: Q=0");
        rst_in = 0; tick(4);

        // Stimulus-Generator: Sweep -8..+8, Setup 4 / Hold 3, Modus 2, CE=1, Policy 2 (=1)
        mode = 2; async_rst_sel = 0; ce_en = 1; en_in = 0; d_in = 0; rst_in = 0;
        setup_win = 4; hold_win = 3; viol_policy = 2; tick(10);
        v0 = viol_cnt; bad = 0; e0 = ev_vhit;
        for (k = -8; k <= 8; k = k + 1) begin
            run_stim(k, 1'b0);
            if (stim_done !== 1'b1) bad = bad + 1;
            if (stim_su !== ((k >= -3) && (k <= 0))) bad = bad + 1;
            if (stim_ho !== ((k >=  1) && (k <= 3))) bad = bad + 1;
            if (stim_q  !== ((k <= -4) ? 1'b0 : 1'b1)) bad = bad + 1;
            if (bad != 0 && k > -9) $display("  STIM off=%0d su=%b ho=%b q=%b", k, stim_su, stim_ho, stim_q);
        end
        check_cond(bad == 0, "T1: Sweep -8..+8: Setup bei -3..0, Hold bei 1..3, sonst Q korrekt");
        check_cond(viol_cnt == v0 + 7, "T2: genau 7 Verletzungen im Sweep");
        check_cond(ev_vhit == e0 + 7, "X1: Event-Log: genau 7 Events mit gekipptem viol_tgl");
        run_stim(-10, 1'b1);
        check_cond(!stim_su && !stim_ho && stim_q === 1'b1, "T3: D 10 Takte vor Flanke: keine Verletzung, Q=D");
        run_stim(10, 1'b1);
        check_cond(!stim_su && !stim_ho && stim_q === 1'b0, "T4: D 10 Takte nach Flanke: keine Verletzung, Q=alter Wert");
        ce_en = 0; run_stim(-1, 1'b1);
        check_cond(!stim_su && !stim_ho, "T5: CE=0: Flanke nicht aktiv, keine Verletzung");
        ce_en = 1; mode = 1; tick(4); run_stim(-2, 1'b0);
        check_cond(stim_su === 1'b1 && stim_q === 1'b1, "T6: Modus 1 Setup-Verletzung, Policy 2 -> Q=1");
        mode = 0; tick(4); run_stim(0, 1'b1);
        check_cond(!stim_su && !stim_ho && stim_q === 1'b1, "T7: Modus 0 (Latch): kein Setup/Hold");
        // Stimulus-Vorrang: Prellen waehrend des Stimulus darf das Ergebnis nicht aendern
        mode = 2; ce_en = 1; viol_policy = 2; setup_win = 4; hold_win = 3; tick(4); bad = 0;
        for (k = -6; k <= 6; k = k + 2) begin
            run_stim_bounce(k, 1'b0, 1'b0);
            if (stim_su !== ((k >= -3) && (k <= 0)) || stim_ho !== ((k >= 1) && (k <= 3)) ||
                stim_q !== ((k <= -4) ? 1'b0 : 1'b1)) begin
                bad = bad + 1; $display("  STIM+BOUNCE(D) off=%0d su=%b ho=%b q=%b", k, stim_su, stim_ho, stim_q);
            end
        end
        check_cond(bad == 0, "B1: Prellen auf D waehrend Stimulus: Ergebnis wie ohne Prellen");
        run_stim_bounce(-10, 1'b1, 1'b1);
        check_cond(!stim_su && !stim_ho && stim_q === 1'b1, "B2: Prellen auf RST waehrend Stimulus: kein Reset, Q=D");
        mode = 0; en_in = 0; tick(4); c0 = change_cnt; bounce_trig = 1; tick(1); bounce_trig = 0; tick(40);
        check_cond(change_cnt > c0, "B3: ohne Stimulus wirkt Prellen wieder");
        viol_policy = 0; setup_win = 0; hold_win = 0; mode = 2; tick(4);

        // Toggle-Bits: clear_cnt und soft_reset lassen sie stehen, CDC kippt pro d_in-Wechsel
        t0 = status_word[10:9]; pulse_clear();
        check_cond(viol_flag === 1'b0 && status_word[10:9] === t0, "X2: clear_cnt loescht Flag, Toggle-Bits bleiben");
        soft_reset = 1; tick(1); soft_reset = 0; tick(3);
        check_cond(status_word[10:9] === t0, "X3: soft_reset laesst Toggle-Bits stehen");
        e1 = ev_chit; e0 = ev_vhit;
        d_in = ~d_in; tick(5); d_in = ~d_in; tick(5); d_in = ~d_in; tick(5);
        check_cond(ev_chit == e1 + 3 && status_word[10] === ~t0[1], "X4: 3 d_in-Wechsel -> 3 CDC-Events, cdc_tgl gekippt");
        check_cond(ev_vhit == e0 && status_word[9] === t0[0], "X5: ohne Flanke kein viol_tgl-Event");

        // Event-Log
        check_cond(evt_count > 7'd0 && evt_time_now > 32'd0, "E1: evt_log hat Eintraege");
        evt_pop_en = 1; tick(1); evt_pop_en = 0; tick(1);
        check_cond(evt_head_ts !== 32'hxxxx_xxxx, "E2: Head nach POP lesbar");

        $display("Summary: %0d/%0d passed (failed=%0d)", pass_cnt, pass_cnt + fail_cnt, fail_cnt);
        if (fail_cnt != 0) $fatal(1, "Simulation failed with %0d errors", fail_cnt);
        $finish;
    end
endmodule
