`timescale 1ns / 1ps
// alu_selftest.v - BIST fuer die 8-Bit-ALU (Stufe 1)
// Treibt den Kern ueber t_a/t_b/t_op/t_cin (Mux im AXI-Wrapper, solange busy),
// vergleicht dessen Ausgaenge mit einer eigenen alu8_ref ueber alle Vektoren
// {cin, b, a} = 0..131071 je freigegebenem OP (opmask), OP 0..15 aufsteigend.
// Pipeline: Stimulus-Register -> Ausgaenge registrieren (+ Injektion) -> Vergleich.
// Wort je Vektor: {upd[3:0], flags N Z C V, r[7:0]} (16 Bit).
// sig: MISR, sig = (sig << 1) ^ (sig[31] ? 04C11DB7 : 0) ^ wort, Start FFFFFFFF.
// Injektion (am Vergleichspunkt, nur Kern-Seite): inj_mode 1 sa0, 2 sa1;
// inj_sel 0..7 = R0..R7, 8 N, 9 Z, 10 C, 11 V. opmask/inj werden beim Start uebernommen.
module alu_selftest (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        start,
    input  wire        abort,
    input  wire [15:0] opmask,
    input  wire [1:0]  inj_mode,
    input  wire [3:0]  inj_sel,
    output reg         busy,
    output reg         done,
    output reg         pass,
    output reg         aborted,
    output reg  [7:0]  t_a,
    output reg  [7:0]  t_b,
    output reg  [3:0]  t_op,
    output reg         t_cin,
    input  wire [7:0]  d_r,
    input  wire [3:0]  d_flags,
    input  wire [3:0]  d_upd,
    output reg  [31:0] err_cnt,
    output reg  [15:0] err_map,
    output reg  [20:0] first_in,    // {cin, op, b, a}
    output reg  [31:0] first_out,   // {erwartet 16 Bit, Kern 16 Bit}
    output reg  [31:0] sig,
    output reg  [31:0] vec_cnt
);
    wire [7:0] e_r;
    wire [3:0] e_flags, e_upd;
    alu8_ref u_ref (.a(t_a), .b(t_b), .op(t_op), .cin(t_cin),
                    .r(e_r), .flags(e_flags), .upd(e_upd));

    reg [15:0] opm;
    reg [1:0]  im;
    reg [3:0]  isel;
    reg        gen, v0, v1, have_err;
    reg [3:0]  p_op;
    reg [16:0] p_idx;
    reg [20:0] s_in;
    reg [15:0] s_dut, s_ref;

    wire        i_on  = (im == 2'd1 || im == 2'd2) && (isel <= 4'd11);
    wire [15:0] imask = i_on ? (16'd1 << ((isel < 4'd8) ? isel : (5'd19 - {1'b0, isel}))) : 16'd0;
    wire [15:0] raw   = {d_upd, d_flags, d_r};
    wire [15:0] w_dut = (im == 2'd2) ? (raw | imask) : (raw & ~imask);

    always @(posedge clk) begin
        if (!rst_n) begin
            busy <= 1'b0; done <= 1'b0; pass <= 1'b0; aborted <= 1'b0;
            gen <= 1'b0; v0 <= 1'b0; v1 <= 1'b0; have_err <= 1'b0;
            t_a <= 8'd0; t_b <= 8'd0; t_op <= 4'd0; t_cin <= 1'b0;
            p_op <= 4'd0; p_idx <= 17'd0; opm <= 16'd0; im <= 2'd0; isel <= 4'd0;
            s_in <= 21'd0; s_dut <= 16'd0; s_ref <= 16'd0;
            err_cnt <= 32'd0; err_map <= 16'd0; first_in <= 21'd0; first_out <= 32'd0;
            sig <= 32'hFFFF_FFFF; vec_cnt <= 32'd0;
        end else if (abort && busy) begin
            busy <= 1'b0; aborted <= 1'b1; gen <= 1'b0; v0 <= 1'b0; v1 <= 1'b0;
        end else if (start && !busy) begin
            busy <= 1'b1; done <= 1'b0; pass <= 1'b0; aborted <= 1'b0;
            gen <= 1'b1; v0 <= 1'b0; v1 <= 1'b0; have_err <= 1'b0;
            p_op <= 4'd0; p_idx <= 17'd0; opm <= opmask; im <= inj_mode; isel <= inj_sel;
            err_cnt <= 32'd0; err_map <= 16'd0; first_in <= 21'd0; first_out <= 32'd0;
            sig <= 32'hFFFF_FFFF; vec_cnt <= 32'd0;
        end else if (busy) begin
            // Stufe 0: naechsten Vektor anlegen
            v0 <= 1'b0;
            if (gen) begin
                if (opm[p_op]) begin
                    {t_cin, t_b, t_a} <= p_idx;
                    t_op  <= p_op;
                    v0    <= 1'b1;
                    p_idx <= p_idx + 17'd1;
                end
                if (!opm[p_op] || p_idx == 17'h1FFFF) begin
                    if (p_op == 4'hF) gen <= 1'b0;
                    else p_op <= p_op + 4'd1;
                end
            end
            // Stufe 1: Ausgaenge von Kern und Referenz registrieren
            v1    <= v0;
            s_in  <= {t_cin, t_op, t_b, t_a};
            s_dut <= w_dut;
            s_ref <= {e_upd, e_flags, e_r};
            // Stufe 2: vergleichen, zaehlen, Signatur
            if (v1) begin
                vec_cnt <= vec_cnt + 32'd1;
                sig     <= {sig[30:0], 1'b0} ^ (sig[31] ? 32'h04C1_1DB7 : 32'd0) ^ {16'd0, s_dut};
                if (s_dut != s_ref) begin
                    if (err_cnt != 32'hFFFF_FFFF) err_cnt <= err_cnt + 32'd1;
                    err_map[s_in[19:16]] <= 1'b1;
                    if (!have_err) begin
                        have_err  <= 1'b1;
                        first_in  <= s_in;
                        first_out <= {s_ref, s_dut};
                    end
                end
            end
            // fertig, wenn Generator und Pipeline leer sind
            if (!gen && !v0 && !v1) begin
                busy <= 1'b0;
                done <= 1'b1;
                pass <= (err_cnt == 32'd0) && (vec_cnt != 32'd0);
            end
        end
    end
endmodule
