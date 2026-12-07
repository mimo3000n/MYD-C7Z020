`timescale 1ns / 1ps
// ttl_7474_core.v - 74x74: zwei D-FFs, je als 6-NAND-Gattermodell und als
// Verhaltensmodell. Alles synchron zu clk (100 MHz), 1 Gatterschritt = 1 Takt.
// pins: [0] D1 [1] CP1 [2] PRE1_n [3] CLR1_n [4] D2 [5] CP2 [6] PRE2_n [7] CLR2_n
// chain=1: FF2.D = Q1, FF2.CP = CP1 (2-FF-Kette, Q2 folgt Q1 eine Flanke spaeter)
// soft_reset loescht Zaehler/Stimulus und wirkt 8 Takte (x Gatterlaufzeit) als CLR auf beide FFs
// (Gatter werden nicht hart gesetzt: das waere bei CP=1 ein Rennen).
// Ab 0x1902: gate_dly = Laufzeit je Gatter in Schritten (0 = 1), gate_inert = Traegheit.
// Stimulus-Vorlauf, -Nachlauf und die Schwing-Grenze wachsen mit der Laufzeit mit.
module ttl_7474_core #(
    parameter integer SIM_MODE = 0,
    parameter integer OSC_LIM  = 256   // Schritte ohne Ruhe -> "schwingt"
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        soft_reset,
    input  wire        clear_cnt,
    input  wire [7:0]  pins_in,
    input  wire        chain,
    input  wire [1:0]  viol_policy,
    input  wire [3:0]  setup_win,
    input  wire [3:0]  hold_win,
    input  wire        jit_en,
    input  wire [1:0]  jit_p,        // Aussetzer je Gatter: p = 2^-(jit_p+1)
    input  wire        gate_run,     // 1 = Gatter laufen jeden Takt
    input  wire        gate_step,    // W1P: ein Gatterschritt bei gate_run=0
    input  wire [3:0]  gate_dly,     // Gatterlaufzeit in Schritten (0 = 1)
    input  wire        gate_inert,   // 1 = Traegheits-, 0 = Transportverzoegerung
    input  wire        gate_gd_en,   // ab 0x1903: Laufzeiten je Gatter und Flanke (1 ... 4)
    input  wire [23:0] gate_gd,
    input  wire        step_clk,     // W1P: CP1-Puls (8 Takte high)
    input  wire        stim_arm,     // W1P: Stimulus an FF1
    input  wire [7:0]  stim_offset,  // t_D - t_Flanke in Takten (signed)
    input  wire        stim_d,
    output wire [5:0]  g1,
    output wire [5:0]  g2,
    output wire        stable1,
    output wire        stable2,
    output wire [3:0]  pins_eff,     // D1, CP1, D2, CP2 wie sie die Modelle sehen
    output wire        q1b,
    output wire        q2b,
    output reg         viol_flag,
    output reg         mism_flag,
    output reg         osc_flag,
    output reg  [31:0] viol_cnt,
    output reg  [31:0] mism_cnt,
    output reg  [15:0] settle_last,  // Dauer der letzten Unruhe von FF1 (Schritte)
    output reg  [15:0] settle_max,
    output wire [15:0] status_word,
    output reg         stim_busy,
    output reg         stim_done,
    output reg         stim_su,
    output reg         stim_ho,
    output reg         stim_qb,
    output reg         stim_qg,
    output reg         stim_osc,     // FF1-Gatter am Ende nicht in Ruhe
    output reg  [15:0] stim_settle,  // unruhige Schritte waehrend RUN
    // Unruhe-Profil von FF1 waehrend RUN (ab 0x1904), Ruecksetzen mit stim_arm
    output reg  [29:0] prof_tg,      // Wechsel je Gatter, 6 x 5 Bit (G1 in [4:0]), saettigend bei 31
    output reg  [8:0]  prof_t_in,    // st_t des letzten Wechsels in G1..G4 (Eingangslatches)
    output reg  [8:0]  prof_t_out,   // st_t des letzten Wechsels in G5/G6 (Ausgangslatch)
    output reg  [15:0] prof_g2lo     // unruhige Schritte mit G2 = 0 (G2 = 0 setzt Q = 1)
);
    wire rst_c = !rst_n || soft_reset;

    (* ASYNC_REG = "TRUE" *) reg [7:0] pin_s1, pin_s2;
    reg [63:0] rng;                  // xorshift64, 64 neue Bits je Takt
    wire [63:0] rng_x1 = rng ^ (rng << 13);
    wire [63:0] rng_x2 = rng_x1 ^ (rng_x1 >> 7);
    wire [63:0] rng_x3 = rng_x2 ^ (rng_x2 << 17);
    reg [3:0]  step_cnt;
    reg [6:0]  sr_cnt;               // soft_reset wirkt 8 x Laufzeit Takte als CLR auf beide FFs
    wire       clr_force = soft_reset || (sr_cnt != 7'd0);
    wire       clr1_n = pin_s2[3] && !clr_force;
    wire       clr2_n = pin_s2[7] && !clr_force;
    reg        viol_tgl, mism_tgl, mism_prev, osc_prev;
    reg [15:0] unst1, unst2;

    // Stimulus (wie 18): Vorlauf, D-Wechsel und Flanke im Abstand offset, Nachlauf.
    // Bei Laufzeit 1: Vorlauf 32, Nachlauf 64 Takte (wie bis 0x1901); je Schritt Laufzeit +16.
    wire [3:0] gn = gate_gd_en ? 4'd4 : (gate_dly == 4'd0) ? 4'd1 : gate_dly;   // Zeitbasis fuer Stimulus/Grenzen
    wire [8:0] st_settle = 9'd16 + {1'b0, gn, 4'd0};
    wire [8:0] st_post   = 9'd48 + {1'b0, gn, 4'd0};
    reg  [15:0] osc_lim;                       // registriert (ab 0x19020001): Multiplikation aus dem Pfad
    reg [1:0] st_state;
    reg [8:0] st_t, st_td, st_te, st_end;
    reg       st_dv, st_clk, st_dtgt;
    wire      stim_act = (st_state != 2'd0);
    wire [8:0] off_abs = stim_offset[7] ? {1'b0, (~stim_offset + 8'd1)} : {1'b0, stim_offset};

    wire d1   = stim_act ? st_dv : pin_s2[0];
    wire cp1  = (stim_act ? st_clk : pin_s2[1]) || (step_cnt != 4'd0);
    wire cp2  = chain ? cp1 : pin_s2[5];
    wire q1g;
    wire d2g  = chain ? q1g : pin_s2[4];
    wire d2b  = chain ? q1b : pin_s2[4];
    assign pins_eff = {cp2, d2g, cp1, d1};

    // Jitter: Gatter i setzt aus, wenn 1..4 Zufallsbits alle 1 sind
    wire [11:0] r0 = rng[11:0], r1 = rng[23:12], r2 = rng[35:24], r3 = rng[47:36];
    wire [11:0] hold_all = {12{jit_en}} & r0 & (jit_p >= 2'd1 ? r1 : 12'hFFF) &
                           (jit_p >= 2'd2 ? r2 : 12'hFFF) & (jit_p == 2'd3 ? r3 : 12'hFFF);
    wire gstep = gate_run || gate_step;

    wire q1n_g, q2g, q2n_g, q1n_b, q2n_b, su1, ho1, su2, ho2;
    ttl7474_nand u_g1 (.clk(clk), .rst_n(rst_n), .step(gstep), .hold(hold_all[5:0]),
        .dly(gate_dly), .inert(gate_inert), .gd_en(gate_gd_en), .gd(gate_gd),
        .d(d1), .cp(cp1), .pre_n(pin_s2[2]), .clr_n(clr1_n),
        .g(g1), .q(q1g), .q_n(q1n_g), .stable(stable1));
    ttl7474_nand u_g2 (.clk(clk), .rst_n(rst_n), .step(gstep), .hold(hold_all[11:6]),
        .dly(gate_dly), .inert(gate_inert), .gd_en(gate_gd_en), .gd(gate_gd),
        .d(d2g), .cp(cp2), .pre_n(pin_s2[6]), .clr_n(clr2_n),
        .g(g2), .q(q2g), .q_n(q2n_g), .stable(stable2));
    ttl7474_beh u_b1 (.clk(clk), .rst(!rst_n), .d(d1), .cp(cp1), .pre_n(pin_s2[2]),
        .clr_n(clr1_n), .policy(viol_policy), .setup_win(setup_win), .hold_win(hold_win),
        .rnd(rng[63]), .q(q1b), .q_n(q1n_b), .viol_su(su1), .viol_ho(ho1));
    ttl7474_beh u_b2 (.clk(clk), .rst(!rst_n), .d(d2b), .cp(cp2), .pre_n(pin_s2[6]),
        .clr_n(clr2_n), .policy(viol_policy), .setup_win(setup_win), .hold_win(hold_win),
        .rnd(rng[62]), .q(q2b), .q_n(q2n_b), .viol_su(su2), .viol_ho(ho2));

    always @(posedge clk) begin
        if (!rst_n) osc_lim <= OSC_LIM;
        else        osc_lim <= OSC_LIM * gn;
    end

    wire viol_now = su1 || ho1 || su2 || ho2;
    wire osc1 = (unst1 >= osc_lim), osc2 = (unst2 >= osc_lim);
    // Abweichung: Gatter in Ruhe, aber anderes Ergebnis als das Verhaltensmodell.
    // Waehrend Unruhe gilt der letzte Vergleich weiter (eine Abweichung = ein Ereignis).
    reg  m1_s, m2_s;
    wire m1 = stable1 ? ({q1g, q1n_g} != {q1b, q1n_b}) : m1_s;
    wire m2 = stable2 ? ({q2g, q2n_g} != {q2b, q2n_b}) : m2_s;
    wire mism = gate_run && (m1 || m2);

    // Ausgaenge nur in Ruhe uebernehmen (Schwingen flutet sonst den Event-Log)
    reg q1s, q1ns, q2s, q2ns;
    integer pk;
    reg [5:0] g1_q;                  // Gatterwerte FF1 vom vorigen Takt (Wechsel erkennen)
    wire [5:0] g1_chg = g1 ^ g1_q;
    assign status_word = {stim_busy, chain, mism_tgl, viol_tgl, mism_flag, viol_flag,
                          osc2, osc1, !stable2, !stable1, q2b, q1b, q2ns, q2s, q1ns, q1s};

    always @(posedge clk) begin
        if (rst_c) begin
            q1s <= 1'b0; q1ns <= 1'b1; q2s <= 1'b0; q2ns <= 1'b1;
            step_cnt <= 4'd0; unst1 <= 16'd0; unst2 <= 16'd0;
            settle_last <= 16'd0; settle_max <= 16'd0;
            viol_flag <= 1'b0; mism_flag <= 1'b0; osc_flag <= 1'b0;
            mism_prev <= 1'b0; osc_prev <= 1'b0; m1_s <= 1'b0; m2_s <= 1'b0;
            st_state <= 2'd0; st_t <= 9'd0; st_td <= 9'd0; st_te <= 9'd0; st_end <= 9'd0;
            st_dv <= 1'b0; st_clk <= 1'b0; st_dtgt <= 1'b0;
            stim_busy <= 1'b0; stim_done <= 1'b0; stim_su <= 1'b0; stim_ho <= 1'b0;
            stim_qb <= 1'b0; stim_qg <= 1'b0; stim_osc <= 1'b0; stim_settle <= 16'd0;
            prof_tg <= 30'd0; prof_t_in <= 9'd0; prof_t_out <= 9'd0; prof_g2lo <= 16'd0;
            g1_q <= g1;
        end else begin
            g1_q <= g1;
            if (stable1) begin q1s <= q1g; q1ns <= q1n_g; end
            if (stable2) begin q2s <= q2g; q2ns <= q2n_g; end
            if (step_clk) step_cnt <= 4'd8;
            else if (step_cnt != 4'd0) step_cnt <= step_cnt - 4'd1;

            // Unruhe zaehlen (in Gatterschritten), Dauer beim Erreichen der Ruhe merken
            if (stable1) begin
                if (unst1 != 16'd0) begin
                    settle_last <= unst1;
                    if (unst1 > settle_max) settle_max <= unst1;
                end
                unst1 <= 16'd0;
            end else if (gstep && unst1 != 16'hFFFF) unst1 <= unst1 + 16'd1;
            if (stable2) unst2 <= 16'd0;
            else if (gstep && unst2 != 16'hFFFF) unst2 <= unst2 + 16'd1;

            mism_prev <= mism; m1_s <= m1; m2_s <= m2;
            osc_prev  <= osc1 || osc2;
            if (viol_now) viol_flag <= 1'b1;
            if (mism && !mism_prev) mism_flag <= 1'b1;
            if ((osc1 || osc2) && !osc_prev) osc_flag <= 1'b1;
            if (clear_cnt) begin
                viol_flag <= 1'b0; mism_flag <= 1'b0; osc_flag <= 1'b0; settle_max <= 16'd0;
            end

            case (st_state)
                2'd0: if (stim_arm) begin
                    st_dtgt <= stim_d; st_dv <= ~stim_d; st_clk <= 1'b0; st_t <= 9'd0;
                    st_td  <= stim_offset[7] ? 9'd0 : off_abs;
                    st_te  <= stim_offset[7] ? off_abs : 9'd0;
                    st_end <= off_abs + st_post;
                    stim_busy <= 1'b1; stim_done <= 1'b0; stim_su <= 1'b0; stim_ho <= 1'b0;
                    stim_settle <= 16'd0; st_state <= 2'd1;
                    prof_tg <= 30'd0; prof_t_in <= 9'd0; prof_t_out <= 9'd0; prof_g2lo <= 16'd0;
                end
                2'd1: if (st_t == st_settle - 9'd1) begin st_t <= 9'd0; st_state <= 2'd2; end
                      else st_t <= st_t + 9'd1;
                default: begin
                    st_t <= st_t + 9'd1;
                    if (st_t == st_td) st_dv  <= st_dtgt;
                    if (st_t == st_te) st_clk <= 1'b1;
                    if (su1) stim_su <= 1'b1;
                    if (ho1) stim_ho <= 1'b1;
                    if (!stable1 && stim_settle != 16'hFFFF) stim_settle <= stim_settle + 16'd1;
                    if (!stable1 && !g1[1] && prof_g2lo != 16'hFFFF) prof_g2lo <= prof_g2lo + 16'd1;
                    if (|g1_chg[3:0]) prof_t_in  <= st_t;
                    if (|g1_chg[5:4]) prof_t_out <= st_t;
                    for (pk = 0; pk < 6; pk = pk + 1)
                        if (g1_chg[pk] && prof_tg[5*pk +: 5] != 5'd31)
                            prof_tg[5*pk +: 5] <= prof_tg[5*pk +: 5] + 5'd1;
                    if (st_t == st_end) begin
                        st_state <= 2'd0; stim_busy <= 1'b0; stim_done <= 1'b1;
                        stim_qb <= q1b; stim_qg <= q1g; stim_osc <= !stable1;
                    end
                end
            endcase
        end
    end

    // Synchronisierer, Zufall und Zaehler: nur rst_n
    always @(posedge clk) begin
        if (!rst_n) begin
            pin_s1 <= 8'hCC; pin_s2 <= 8'hCC;      // PRE_n = CLR_n = 1
            sr_cnt <= 7'd0;
            rng <= 64'h9E37_79B9_7F4A_7C15;
            viol_tgl <= 1'b0; mism_tgl <= 1'b0; viol_cnt <= 32'd0; mism_cnt <= 32'd0;
        end else begin
            pin_s1 <= pins_in; pin_s2 <= pin_s1;
            if (soft_reset) sr_cnt <= {gn, 3'd0};
            else if (sr_cnt != 7'd0) sr_cnt <= sr_cnt - 7'd1;
            rng <= rng_x3;
            if (viol_now && !soft_reset) viol_tgl <= ~viol_tgl;
            if (mism && !mism_prev && !soft_reset) mism_tgl <= ~mism_tgl;
            if (clear_cnt) begin viol_cnt <= 32'd0; mism_cnt <= 32'd0; end
            else begin
                if (viol_now && !soft_reset) viol_cnt <= viol_cnt + 32'd1;
                if (mism && !mism_prev && !soft_reset) mism_cnt <= mism_cnt + 32'd1;
            end
        end
    end
endmodule
