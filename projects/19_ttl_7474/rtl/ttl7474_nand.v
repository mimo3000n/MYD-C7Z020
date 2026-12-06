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
// hold[i]=1 laesst Gatter i einen Schritt aus (Laufzeit-Jitter von aussen).
// Aendert sich dly oder inert, werden Laufzeitketten und Zaehler auf den Ist-Zustand gesetzt.
module ttl7474_nand (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       step,      // Gatter-Schritt (1 = jeder Takt)
    input  wire [5:0] hold,      // Gatter i haelt diesen Schritt
    input  wire [3:0] dly,       // Gatterlaufzeit in Schritten (0 = 1)
    input  wire       inert,     // 1 = Traegheitsverzoegerung
    input  wire       d,
    input  wire       cp,
    input  wire       pre_n,
    input  wire       clr_n,
    output reg  [5:0] g,         // [0]=G1 ... [3]=G4, [4]=Q, [5]=/Q
    output wire       q,
    output wire       q_n,
    output wire       stable     // nichts unterwegs, kein Gatter wuerde sich aendern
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

    wire [3:0]  n    = (dly == 4'd0) ? 4'd1 : dly;
    wire [13:0] mask = (14'd1 << (n - 4'd1)) - 14'd1;   // die n-1 juengsten Stufen
    reg  [4:0]  cfg_q;
    wire        cfg_chg = ({inert, n} != cfg_q);
    wire [5:0]  pend;

    assign q      = g[4];
    assign q_n    = g[5];
    assign stable = (g_nxt == g) && (pend == 6'd0);

    genvar gi;
    generate
        for (gi = 0; gi < 6; gi = gi + 1) begin : gate
            reg [13:0] dl;        // Transport: Werte unterwegs, [0] = juengster
            reg [3:0]  cnt;       // Traegheit: Schritte in Folge mit g_nxt != g
            wire       tap = (n == 4'd1) ? g_nxt[gi] : dl[n - 4'd2];
            assign pend[gi] = !inert && |((dl ^ {14{g[gi]}}) & mask);

            always @(posedge clk) begin
                if (!rst_n) begin
                    g[gi] <= G_INIT[gi];
                    dl    <= {14{G_INIT[gi]}};
                    cnt   <= 4'd0;
                end else if (cfg_chg) begin
                    dl    <= {14{g[gi]}};
                    cnt   <= 4'd0;
                end else if (step && !hold[gi]) begin
                    if (inert) begin
                        if (g_nxt[gi] == g[gi])
                            cnt <= 4'd0;
                        else if (cnt + 4'd1 >= n) begin
                            g[gi] <= g_nxt[gi];
                            cnt   <= 4'd0;
                        end else
                            cnt <= cnt + 4'd1;
                    end else begin
                        dl    <= {dl[12:0], g_nxt[gi]};
                        g[gi] <= tap;
                    end
                end
            end
        end
    endgenerate

    always @(posedge clk) begin
        if (!rst_n) cfg_q <= 5'd1;
        else        cfg_q <= {inert, n};
    end
endmodule
