`timescale 1ns / 1ps

module jk_counter_sync (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       clk_ce,
    input  wire       dir,
    input  wire       load_en,
    input  wire [3:0] load_val,
    input  wire       preset_all,
    input  wire       clear_all,
    output wire [3:0] q,
    output wire [3:0] q_n,
    output wire [3:0] jk_in,
    output wire [3:0] q_next,
    output wire       rco
);
    wire c0 = dir ? q_n[0] : q[0];
    wire c1 = dir ? q_n[1] : q[1];
    wire c2 = dir ? q_n[2] : q[2];
    wire c3 = dir ? q_n[3] : q[3];

    assign jk_in[0] = 1'b1;
    assign jk_in[1] = c0;
    assign jk_in[2] = c0 & c1;
    assign jk_in[3] = c0 & c1 & c2;
    assign rco      = c0 & c1 & c2 & c3;
    assign q_next   = q ^ jk_in;

    wire [3:0] ff_clear;
    wire [3:0] ff_preset;
    wire [3:0] ff_invalid;

    assign ff_clear  = {4{clear_all}} | ({4{~preset_all & load_en}} & ~load_val);
    assign ff_preset = {4{~clear_all}} & ({4{preset_all}} | ({4{load_en}} & load_val));

    jk_flipflop_core u_ff0 (
        .clk(clk), .rst_n(rst_n), .clk_ce(clk_ce),
        .j(jk_in[0]), .k(jk_in[0]),
        .preset(ff_preset[0]), .clear(ff_clear[0]),
        .q(q[0]), .q_n(q_n[0]), .invalid(ff_invalid[0])
    );

    jk_flipflop_core u_ff1 (
        .clk(clk), .rst_n(rst_n), .clk_ce(clk_ce),
        .j(jk_in[1]), .k(jk_in[1]),
        .preset(ff_preset[1]), .clear(ff_clear[1]),
        .q(q[1]), .q_n(q_n[1]), .invalid(ff_invalid[1])
    );

    jk_flipflop_core u_ff2 (
        .clk(clk), .rst_n(rst_n), .clk_ce(clk_ce),
        .j(jk_in[2]), .k(jk_in[2]),
        .preset(ff_preset[2]), .clear(ff_clear[2]),
        .q(q[2]), .q_n(q_n[2]), .invalid(ff_invalid[2])
    );

    jk_flipflop_core u_ff3 (
        .clk(clk), .rst_n(rst_n), .clk_ce(clk_ce),
        .j(jk_in[3]), .k(jk_in[3]),
        .preset(ff_preset[3]), .clear(ff_clear[3]),
        .q(q[3]), .q_n(q_n[3]), .invalid(ff_invalid[3])
    );
endmodule
