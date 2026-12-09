`timescale 1ns / 1ps
// mux_core.v - Lernkern 22: Multiplexer in fuenf Schreibweisen
//   mux2      : y = s ? d1 : d0
//   mux4_tern : verschachteltes ? :
//   mux4_case : case in always @(*)
//   mux4_idx  : Index d[sel]
//   mux4_gate : UND-ODER-Gatterform (Summe von Produkten)
// Jede Variante ist ein eigenes Modul; keep_hierarchy verhindert, dass Vivado
// die gleichwertigen mux4 zu einer einzigen LUT zusammenlegt (cells.rpt je Instanz).

module mux2 (input wire d0, input wire d1, input wire s, output wire y);
    assign y = s ? d1 : d0;
endmodule

module mux4_tern (input wire [3:0] d, input wire [1:0] sel, output wire y);
    assign y = sel[1] ? (sel[0] ? d[3] : d[2])
                      : (sel[0] ? d[1] : d[0]);
endmodule

module mux4_case (input wire [3:0] d, input wire [1:0] sel, output reg y);
    always @(*) begin
        case (sel)
            2'd0: y = d[0];
`ifdef BUG_CASE
            2'd1: y = d[2];          // Gegenprobe: Zweige 1 und 2 vertauscht
            2'd2: y = d[1];
`else
            2'd1: y = d[1];
            2'd2: y = d[2];
`endif
`ifdef LATCH_CASE
            // Latch-Uebung: Zweig 3 und default fehlen -> bei sel = 3 haelt y seinen Wert
`else
            2'd3: y = d[3];
            default: y = 1'bx;
`endif
        endcase
    end
endmodule

module mux4_idx (input wire [3:0] d, input wire [1:0] sel, output wire y);
`ifdef BUG_IDX
    assign y = d[~sel];              // Gegenprobe: invertierter Index
`else
    assign y = d[sel];
`endif
endmodule

module mux4_gate (input wire [3:0] d, input wire [1:0] sel, output wire y);
    assign y = (d[0] & ~sel[1] & ~sel[0]) | (d[1] & ~sel[1] &  sel[0])
             | (d[2] &  sel[1] & ~sel[0]) | (d[3] &  sel[1] &  sel[0]);
endmodule

// Kern: Ports wie die Vorlage 99_bbtpl
//   x[3:0] = d0..d3, x[5:4] = sel; mux2 nutzt d0, d1 und sel[0]
//   y[0] = mux2, y[3..6] = tern, case, idx, gate; err = mux4 uneinig
module mux_core (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        tick,
    input  wire [15:0] x,
    input  wire [7:0]  cfg,
    output wire [15:0] y,
    output wire        err,
    output wire [31:0] aux,
    output wire [6:0]  la
);
    wire [3:0] d   = x[3:0];
    wire [1:0] sel = x[5:4];
    wire y2, y4_tern, y4_case, y4_idx, y4_gate;

    (* keep_hierarchy = "yes" *) mux2      u_mux2 (.d0(d[0]), .d1(d[1]), .s(sel[0]), .y(y2));
    (* keep_hierarchy = "yes" *) mux4_tern u_tern (.d(d), .sel(sel), .y(y4_tern));
    (* keep_hierarchy = "yes" *) mux4_case u_case (.d(d), .sel(sel), .y(y4_case));
    (* keep_hierarchy = "yes" *) mux4_idx  u_idx  (.d(d), .sel(sel), .y(y4_idx));
    (* keep_hierarchy = "yes" *) mux4_gate u_gate (.d(d), .sel(sel), .y(y4_gate));

    assign y   = {9'd0, y4_gate, y4_idx, y4_case, y4_tern, 2'b00, y2};
    assign err = (y4_tern != y4_case) | (y4_tern != y4_idx) | (y4_tern != y4_gate);
    assign aux = 32'd0;
    assign la  = {y4_gate, y4_idx, y4_case, y4_tern, y2, sel};
endmodule
