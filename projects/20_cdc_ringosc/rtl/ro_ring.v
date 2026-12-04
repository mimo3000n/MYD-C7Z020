`timescale 1ns / 1ps
// ro_ring.v - Ringoszillator fuer die Synthese (nur Vivado, nicht fuer Icarus)
// STAGES Invertierungen (ungerade): 1x LUT2 als NAND mit Enable + (STAGES-1)x LUT1.
// en=0: Ring steht, ro=1. Die Frequenz ergibt sich aus LUT- und Leitungslaufzeiten
// (Platzierung, Temperatur, VCCINT) und ist bei jedem Build anders.
// ro geht ueber einen BUFG und taktet NUR den Teiler im Kern; im uebrigen Design
// ist der Ring ein Datensignal hinter Synchronisierern.
module ro_ring #(
    parameter integer STAGES  = 15,
    parameter integer SEED    = 7,   // nur Simulationsmodell
    parameter integer SIM_PPM = 0    // nur Simulationsmodell
) (
    input  wire en,
    output wire ro
);
    (* DONT_TOUCH = "TRUE", ALLOW_COMBINATORIAL_LOOPS = "TRUE" *) wire [STAGES-1:0] n;

    (* DONT_TOUCH = "TRUE" *)
    LUT2 #(.INIT(4'h7)) u_nand (.O(n[0]), .I0(en), .I1(n[STAGES-1]));

    genvar i;
    generate
        for (i = 1; i < STAGES; i = i + 1) begin : g_inv
            (* DONT_TOUCH = "TRUE" *)
            LUT1 #(.INIT(2'b01)) u_inv (.O(n[i]), .I0(n[i-1]));
        end
    endgenerate

    BUFG u_bufg (.I(n[STAGES-1]), .O(ro));
endmodule
