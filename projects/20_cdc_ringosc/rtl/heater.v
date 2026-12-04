`timescale 1ns / 1ps
// heater.v - Heizer fuer reproduzierbare Temperaturstufen (BTI-Test, HW 0x2003_0000)
// GROUPS Ringschieberegister mit je FF_PER_GROUP FFs und Muster 0101...: bei en kippt
// jedes FF in jedem Takt. Kein SRL (shreg_extract no), DONT_TOUCH gegen Wegoptimieren.
// tap haengt an einem FF je Gruppe, damit der Heizer einen Lastpfad hat.
module heater #(
    parameter integer GROUPS       = 4,
    parameter integer FF_PER_GROUP = 4096
) (
    input  wire              clk,
    input  wire [GROUPS-1:0] en,
    output wire              tap
);
    wire [GROUPS-1:0] taps;
    genvar g;
    generate
        for (g = 0; g < GROUPS; g = g + 1) begin : g_grp
            (* DONT_TOUCH = "TRUE", shreg_extract = "no" *)
            reg [FF_PER_GROUP-1:0] sh = {(FF_PER_GROUP/2){2'b01}};
            (* MAX_FANOUT = 256 *) reg en_r = 1'b0;
            always @(posedge clk) begin
                en_r <= en[g];
                if (en_r) sh <= {sh[FF_PER_GROUP-2:0], sh[FF_PER_GROUP-1]};
            end
            assign taps[g] = sh[0];
        end
    endgenerate
    assign tap = ^taps;
endmodule
