`timescale 1ns / 1ps
// ttl7474_nand.v - eine Haelfte des 74x74 aus 6 NAND3 (Logikbild TI SN7474)
//   G1 = NAND(PRE_n, G4, G2)      G2 = NAND(G1, CLR_n, CP)
//   G3 = NAND(G2, CP, G4)         G4 = NAND(G3, CLR_n, D)
//   G5 = Q  = NAND(PRE_n, G2, G6) G6 = /Q = NAND(G5, G3, CLR_n)
// Jedes Gatter ist ein Register: neuer Ausgang = NAND der Werte des vorigen
// Schritts (Einheitsverzoegerung, 1 Schritt = 1 Takt = 10 ns).
// hold[i]=1 laesst Gatter i einen Schritt aus (Laufzeit-Jitter von aussen).
// Ohne Jitter schwingt der Ausgangslatch nach gleichzeitigem Loslassen von
// PRE_n und CLR_n endlos (Q = /Q, Periode 2 Schritte) - wie ein idealer Chip.
module ttl7474_nand (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       step,      // Gatter-Schritt (1 = jeder Takt)
    input  wire [5:0] hold,      // Gatter i haelt diesen Schritt
    input  wire       d,
    input  wire       cp,
    input  wire       pre_n,
    input  wire       clr_n,
    output reg  [5:0] g,         // [0]=G1 ... [3]=G4, [4]=Q, [5]=/Q
    output wire       q,
    output wire       q_n,
    output wire       stable     // kein Gatter wuerde sich aendern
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

    assign q      = g[4];
    assign q_n    = g[5];
    assign stable = (g_nxt == g);

    integer i;
    always @(posedge clk) begin
        if (!rst_n)
            g <= G_INIT;
        else if (step)
            for (i = 0; i < 6; i = i + 1)
                if (!hold[i]) g[i] <= g_nxt[i];
    end
endmodule
