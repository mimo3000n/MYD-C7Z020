`timescale 1ns / 1ps
// ro_ring_sim.v - Verhaltensmodell des Rings fuer Icarus (sim.sh nimmt diese Datei)
// Halbperiode ~ STAGES * 0.48 ns (15 Stufen: ~69 MHz) mit normalverteiltem Jitter.
// Wie die Hardware: en=0 -> ro=1, der Ring steht.
module ro_ring #(
    parameter integer STAGES = 15,
    parameter integer SEED   = 7,
    parameter integer SIM_PPM = 0     // Ring um x ppm langsamer (REF-Ring im Test)
) (
    input  wire en,
    output reg  ro
);
    localparam real HALF_NS = STAGES * 0.4813 * (1.0 + SIM_PPM * 1.0e-6);  // bewusst kein rationales Verhaeltnis zu 10 ns
    localparam real JIT_NS  = 0.05;
    integer seed = SEED;
    real    d;

    initial ro = 1'b1;
    always begin
        if (!en) begin
            ro = 1'b1;
            wait (en);
        end
        d = HALF_NS + JIT_NS * ($dist_normal(seed, 0, 1000) / 1000.0);
        #(d) if (en) ro = ~ro;
    end
endmodule
