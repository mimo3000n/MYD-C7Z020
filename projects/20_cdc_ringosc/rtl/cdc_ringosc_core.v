`timescale 1ns / 1ps
// cdc_ringosc_core.v - Ringoszillator als echte asynchrone Quelle (HW 0x2002_0000)
// Ring-Domaene: Teiler ro_div (getaktet vom Ring), async_q = ro_div[div_k] als FF-Ausgang.
// clk-Domaene (100 MHz): Frequenzzaehler (ro/16 ueber 2-FF), zwei parallele 2-FF-
// Synchronisierer A/B (Uneinigkeit -> Abtastfenster dt), Messfenster, Jitter-RNG.
module cdc_ringosc_core #(
    parameter integer SIM_MODE    = 0,
    parameter integer STAGES      = 15,
    parameter integer SIM_SKEW_PS = 0      // nur Simulation: Pfad B um x ps verzoegert
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        ro_en,
    input  wire        one_ff,      // 1: Zaehlpfad nimmt die erste Stufe (1 FF)
    input  wire [4:0]  div_k,       // async = ro / 2^(k+1), k = 0..23
    input  wire        clear,       // W1P: Zaehler, Fenster und RNG loeschen
    input  wire        win_start,   // W1P: Messfenster starten
    input  wire [15:0] win_ms,      // Fensterlaenge in ms (0 -> 1)
    input  wire        rng_en,
    input  wire [3:0]  rng_exp,     // RNG: ein Rohbit alle 2^n Takte
    input  wire        log_lvl,     // Pegel des Synchronisierers ins Statuswort (Event-Log)
    output reg  [31:0] freq_cnt,    // Flanken von ro/16 pro Torzeit (HW: 1 s)
    output reg         freq_valid,
    output reg  [31:0] cdc_cnt,     // Flanken nach dem Synchronisierer im Fenster
    output reg  [31:0] dis_cnt,     // Takte mit A != B im Fenster
    output reg         win_busy,
    output reg         win_done,
    output wire        sync_lvl,
    output reg  [31:0] rng_data,
    output reg  [31:0] rng_cnt,     // erzeugte Bits nach Von-Neumann
    output reg  [31:0] rng_raw,     // Rohbits
    output wire [15:0] status_word
);
    localparam integer GATE_CYC = (SIM_MODE != 0) ? 2000 : 100_000_000;
    localparam integer MS_CYC   = (SIM_MODE != 0) ? 100  : 100_000;

    // ---------------- Ring-Domaene ----------------
    wire ro_clk;
    ro_ring #(.STAGES(STAGES)) u_ring (.en(ro_en), .ro(ro_clk));

    reg [23:0] ro_div  = 24'd0;
    reg        async_q = 1'b0;
    always @(posedge ro_clk) begin
        ro_div  <= ro_div + 24'd1;
        async_q <= ro_div[div_k];   // div_k quasi-statisch (false path)
    end

    // ---------------- clk-Domaene ----------------
    wire async_b;
    generate
        if (SIM_SKEW_PS > 0) begin : g_skew
            assign #(SIM_SKEW_PS * 0.001) async_b = async_q;
        end else begin : g_noskew
            assign async_b = async_q;
        end
    endgenerate

    (* ASYNC_REG = "TRUE" *) reg sa1, sa2;
    (* ASYNC_REG = "TRUE" *) reg sb1, sb2;
    (* ASYNC_REG = "TRUE" *) reg [1:0] f_sync;
    (* ASYNC_REG = "TRUE" *) reg [1:0] r_sync;
    always @(posedge clk) begin
        sa1 <= async_q;  sa2 <= sa1;
        sb1 <= async_b;  sb2 <= sb1;
        f_sync <= {f_sync[0], ro_div[3]};
        r_sync <= {r_sync[0], ro_div[0]};
    end

    assign sync_lvl = one_ff ? sa1 : sa2;
    wire dis = sa2 ^ sb2;

    reg        lvl_prev, f_prev, dis_tgl, have_b0, b0;
    reg [26:0] gate;
    reg [31:0] f_acc;
    reg [16:0] ms_left, ms_div;
    reg [15:0] r_div;
    wire       f_rise = f_sync[1] & ~f_prev;
    wire       edge_e = sync_lvl ^ lvl_prev;
    wire [15:0] r_lim = (16'd1 << rng_exp) - 16'd1;
    wire       r_tick = (r_div == 16'd0);

    always @(posedge clk) begin
        if (!rst_n) begin
            lvl_prev <= 1'b0; f_prev <= 1'b0; dis_tgl <= 1'b0;
            gate <= 27'd0; f_acc <= 32'd0; freq_cnt <= 32'd0; freq_valid <= 1'b0;
            cdc_cnt <= 32'd0; dis_cnt <= 32'd0; win_busy <= 1'b0; win_done <= 1'b0;
            ms_left <= 17'd0; ms_div <= 17'd0;
            r_div <= 16'd0; have_b0 <= 1'b0; b0 <= 1'b0;
            rng_data <= 32'd0; rng_cnt <= 32'd0; rng_raw <= 32'd0;
        end else begin
            lvl_prev <= sync_lvl;
            f_prev   <= f_sync[1];

            // Frequenzzaehler: Torzeit GATE_CYC, Ergebnis am Ende jeder Torzeit
            if (gate == GATE_CYC - 1) begin
                gate <= 27'd0; freq_cnt <= f_acc + f_rise; f_acc <= 32'd0; freq_valid <= 1'b1;
            end else begin
                gate <= gate + 27'd1; f_acc <= f_acc + f_rise;
            end

            // Messfenster
            if (clear) begin
                cdc_cnt <= 32'd0; dis_cnt <= 32'd0; win_busy <= 1'b0; win_done <= 1'b0;
            end else if (win_start) begin
                cdc_cnt <= 32'd0; dis_cnt <= 32'd0; win_busy <= 1'b1; win_done <= 1'b0;
                ms_left <= (win_ms == 16'd0) ? 17'd1 : {1'b0, win_ms};
                ms_div  <= 17'd0;
            end else if (win_busy) begin
                cdc_cnt <= cdc_cnt + edge_e;
                dis_cnt <= dis_cnt + dis;
                if (dis) dis_tgl <= ~dis_tgl;
                if (ms_div == MS_CYC - 1) begin
                    ms_div <= 17'd0;
                    if (ms_left == 17'd1) begin win_busy <= 1'b0; win_done <= 1'b1; end
                    ms_left <= ms_left - 17'd1;
                end else begin
                    ms_div <= ms_div + 17'd1;
                end
            end

            // RNG: Rohbit alle 2^rng_exp Takte, Von-Neumann (01 -> 0, 10 -> 1)
            r_div <= (r_div >= r_lim) ? 16'd0 : r_div + 16'd1;
            if (clear) begin
                have_b0 <= 1'b0; rng_data <= 32'd0; rng_cnt <= 32'd0; rng_raw <= 32'd0;
            end else if (rng_en && r_tick) begin
                rng_raw <= rng_raw + 32'd1;
                if (!have_b0) begin
                    b0 <= r_sync[1]; have_b0 <= 1'b1;
                end else begin
                    have_b0 <= 1'b0;
                    if (b0 != r_sync[1]) begin
                        rng_data <= {rng_data[30:0], b0};
                        rng_cnt  <= rng_cnt + 32'd1;
                    end
                end
            end
        end
    end

    // Statuswort (Kacheln + Event-Log): [0] ro_en [1] Pegel (nur mit log_lvl) [2] win_busy
    // [3] one_ff [4] freq_valid [5] dis_tgl (kippt je Uneinigkeit) [6] rng_en [7] win_done
    assign status_word = {8'd0, win_done, rng_en, dis_tgl, freq_valid, one_ff, win_busy,
                          log_lvl & sync_lvl, ro_en};
endmodule
