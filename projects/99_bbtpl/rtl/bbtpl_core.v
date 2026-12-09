`timescale 1ns / 1ps
// bbtpl_core.v - Platzhalter-Kern der Grundbaustein-Vorlage
// Im neuen Projekt durch den Lernkern ersetzen; die Ports bleiben gleich:
//   x/cfg/tick -> y/err/aux/la. Rein kombinatorisch, clk/rst_n/tick
//   brauchen erst die sequentiellen Bausteine.
module bbtpl_core (
    input  wire        clk,     // 100 MHz (FCLK_CLK0)
    input  wire        rst_n,   // synchron, aktiv low
    input  wire        tick,    // 1-Takt-Puls je Schritt (auto oder step)
    input  wire [15:0] x,       // Eingaenge, registriert (INPUTS bzw. Auto-Zaehler)
    input  wire [7:0]  cfg,     // LA_CFG[7:0]
    output wire [15:0] y,       // Ausgaenge -> STATUS[15:0]
    output wire        err,     // Selbstpruefung -> ERR_CNT
    output wire [31:0] aux,     // frei -> AUX (0x34)
    output wire [6:0]  la       // J13 la[6:0]; la[7] = Trigger aus dem Wrapper
);
    assign y   = ~x;
    assign err = 1'b0;
    assign aux = 32'd0;
    assign la  = {(cfg[0] ? y[2:0] : x[6:4]), x[3:0]};
endmodule
