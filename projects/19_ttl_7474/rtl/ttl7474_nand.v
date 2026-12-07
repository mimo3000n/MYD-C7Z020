`timescale 1ns / 1ps
// ttl7474_nand.v - eine Haelfte des 74x74 aus 6 NAND3 (Logikbild TI SN7474)
//   G1 = NAND(PRE_n, G4, G2)      G2 = NAND(G1, CLR_n, CP)
//   G3 = NAND(G2, CP, G4)         G4 = NAND(G3, CLR_n, D)
//   G5 = Q  = NAND(PRE_n, G2, G6) G6 = /Q = NAND(G5, G3, CLR_n)
// Jedes Gatter ist ein Register; g_nxt ist das NAND der aktuellen Werte.
// Laufzeit je Gatter: dly Schritte (0 und 1 = 1 Schritt = Modell bis 0x1901), ab 0x1902:
//   Transport (inert=0): g(t+dly) = g_nxt(t), jeder Puls laeuft durch (Schieberegister).
//   Traegheit (inert=1): g uebernimmt g_nxt erst, wenn es dly Schritte am Stueck
//                        anders war; kuerzere Pulse werden verschluckt.
// Ab 0x1903 mit gd_en = 1: eigene Laufzeit je Gatter und Flanke, nr = steigend, nf = fallend
//   (gd[4k+1:4k] = nr-1, gd[4k+3:4k+2] = nf-1, 1 ... 4 Schritte); dly gilt dann nicht.
//   Transport: g = tap(nr) | tap(nf) fuer nr <= nf, sonst tap(nr) & tap(nf). Steigende Flanken
//   kommen nach nr, fallende nach nf Schritten; Pulse kuerzer als |nr - nf| werden verschluckt.
//   Traegheit: der neue Wert muss nr (nach 1) bzw. nf (nach 0) Schritte am Stueck anliegen.
// hold[i]=1 laesst Gatter i einen Schritt aus (Laufzeit-Jitter von aussen).
// Die Konfiguration wirkt einen Takt nach dem Schreiben (Register, Timing). Aendert sie sich,
// werden Laufzeitketten und Zaehler auf den Ist-Zustand gesetzt.
module ttl7474_nand (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        step,      // Gatter-Schritt (1 = jeder Takt)
    input  wire [5:0]  hold,      // Gatter i haelt diesen Schritt
    input  wire [3:0]  dly,       // gemeinsame Gatterlaufzeit in Schritten (0 = 1)
    input  wire        inert,     // 1 = Traegheitsverzoegerung
    input  wire        gd_en,     // 1 = Laufzeiten je Gatter und Flanke aus gd
    input  wire [23:0] gd,        // je Gatter k: [4k+1:4k] nr-1, [4k+3:4k+2] nf-1
    input  wire        d,
    input  wire        cp,
    input  wire        pre_n,
    input  wire        clr_n,
    output reg  [5:0]  g,         // [0]=G1 ... [3]=G4, [4]=Q, [5]=/Q
    output wire        q,
    output wire        q_n,
    output wire        stable     // nichts unterwegs, kein Gatter wuerde sich aendern
);
    // Ruhezustand bei CP=0, D=0, PRE_n=CLR_n=1, Q=0
    localparam [5:0] G_INIT = 6'b10_1110;

    wire [5:0] g_nxt;
    assign g_nxt[0] = ~(pre_n & g[3] & g[1]);
    assign g_nxt[1] = ~(g[0]  & clr_n & cp);
    assign g_nxt[2] = ~(g[1]  & cp & g[3]);
    assign g_nxt[3] = ~(g[2]  & clr_n & d);
    assign g_nxt[4] = ~(pre_n & g[1] & g[5]);
    assign g_nxt[5] = ~(g[4]  & g[2] & clr_n);

    wire [3:0]  n_in = (dly == 4'd0) ? 4'd1 : dly;
    reg         inert_r;
    reg         cfg_q_i;
    reg  [47:0] cfg_q;                // {nf, nr} aller Gatter vom vorigen Takt
    wire [47:0] cfg_now;
    wire        cfg_chg = ({inert_r, cfg_now} != {cfg_q_i, cfg_q});
    wire [5:0]  pend;
    assign q      = g[4];
    assign q_n    = g[5];
    assign stable = (g_nxt == g) && (pend == 6'd0);

    genvar gi;
    generate
        for (gi = 0; gi < 6; gi = gi + 1) begin : gate
            reg [13:0] dl;        // Transport: Werte unterwegs, [0] = juengster
            reg [3:0]  cnt;       // Traegheit: Schritte in Folge mit g_nxt != g
            reg [3:0]  nr, nf;    // Laufzeit steigend / fallend (registriert)
            reg [13:0] mask;      // die max(nr, nf) - 1 juengsten Stufen
            reg        r_le_f;    // nr <= nf
            wire [3:0] nr_in = gd_en ? {2'd0, gd[4*gi +: 2]} + 4'd1     : n_in;
            wire [3:0] nf_in = gd_en ? {2'd0, gd[4*gi + 2 +: 2]} + 4'd1 : n_in;
            wire [3:0] nm_in = (nr_in > nf_in) ? nr_in : nf_in;
            wire       tap_r = (nr == 4'd1) ? g_nxt[gi] : dl[nr - 4'd2];
            wire       tap_f = (nf == 4'd1) ? g_nxt[gi] : dl[nf - 4'd2];
            assign cfg_now[8*gi +: 8] = {nf, nr};
            assign pend[gi] = !inert_r && |((dl ^ {14{g[gi]}}) & mask);

            always @(posedge clk) begin
                if (!rst_n) begin
                    nr <= 4'd1; nf <= 4'd1; mask <= 14'd0; r_le_f <= 1'b1;
                end else begin
                    nr <= nr_in; nf <= nf_in; r_le_f <= (nr_in <= nf_in);
                    mask <= (14'd1 << (nm_in - 4'd1)) - 14'd1;
                end
            end

            always @(posedge clk) begin
                if (!rst_n) begin
                    g[gi] <= G_INIT[gi];
                    dl    <= {14{G_INIT[gi]}};
                    cnt   <= 4'd0;
                end else if (cfg_chg) begin
                    dl    <= {14{g[gi]}};
                    cnt   <= 4'd0;
                end else if (step && !hold[gi]) begin
                    if (inert_r) begin
                        if (g_nxt[gi] == g[gi])
                            cnt <= 4'd0;
                        else if (cnt + 4'd1 >= (g_nxt[gi] ? nr : nf)) begin
                            g[gi] <= g_nxt[gi];
                            cnt   <= 4'd0;
                        end else
                            cnt <= cnt + 4'd1;
                    end else begin
                        dl    <= {dl[12:0], g_nxt[gi]};
                        g[gi] <= r_le_f ? (tap_r | tap_f) : (tap_r & tap_f);
                    end
                end
            end
        end
    endgenerate

    always @(posedge clk) begin
        if (!rst_n) begin
            inert_r <= 1'b0; cfg_q_i <= 1'b0; cfg_q <= {6{8'h11}};
        end else begin
            inert_r <= inert;
            cfg_q_i <= inert_r;
            cfg_q   <= cfg_now;
        end
    end
endmodule
