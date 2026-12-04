`timescale 1ns / 1ps
// cdc_ringosc_core.v - Ringoszillator als echte asynchrone Quelle (HW 0x2003_0000)
// Ring-Domaene: Teiler ro_div (getaktet vom Ring), async_q = ro_div[div_k] als FF-Ausgang.
// clk-Domaene (100 MHz): Frequenzzaehler (ro/16 ueber 2-FF), zwei parallele 2-FF-
// Synchronisierer A/B (Uneinigkeit -> Abtastfenster dt), Messfenster, Jitter-RNG.
// Ab 0x2003: zweiter Ring REF fuer den BTI-Test. Beide Ringe werden in derselben Torzeit
// gezaehlt; f_DUT/f_REF ist frei von Temperatur, VCCINT und dem Fehler des 100-MHz-Takts.
// Messtor = jede 2^meas_exp-te Torzeit. DC-Stress: DUT steht ausser im Messtor still.
module cdc_ringosc_core #(
    parameter integer SIM_MODE    = 0,
    parameter integer STAGES      = 15,
    parameter integer SIM_SKEW_PS = 0,     // nur Simulation: Pfad B um x ps verzoegert
    parameter integer SIM_REF_PPM = 0      // nur Simulation: REF-Ring um x ppm langsamer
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
    input  wire        dut_dc,      // 1: DUT geparkt (DC-Stress), laeuft nur im Messtor
    input  wire        ref_burst,   // 1: REF laeuft im Messtor
    input  wire        ref_cont,    // 1: REF laeuft dauernd
    input  wire [3:0]  meas_exp,    // Messtor alle 2^n Torzeiten
    input  wire        heat_on,     // nur fuers Statuswort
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
    output reg  [31:0] ref_cnt,     // REF-Flanken/16 der letzten Torzeit
    output reg  [31:0] s_dut,       // DUT im letzten Messtor
    output reg  [31:0] s_ref,       // REF im selben Messtor
    output reg  [31:0] s_seq,       // Zahl der Messtore
    output reg  [31:0] gate_cnt,    // Zahl der Torzeiten
    output wire        meas_now,    // laufende Torzeit ist ein Messtor
    output wire [7:0]  la,          // J13 -> DSLogic (nur Beobachtung)
    output wire [15:0] status_word
);
    localparam integer GATE_CYC = (SIM_MODE != 0) ? 2000 : 100_000_000;
    localparam integer MS_CYC   = (SIM_MODE != 0) ? 100  : 100_000;

    // ---------------- Ring-Domaene ----------------
    reg  en_dut_r = 1'b0, en_ref_r = 1'b0;
    wire ro_clk, ref_clk;
    ro_ring #(.STAGES(STAGES), .SEED(7))  u_ring     (.en(en_dut_r), .ro(ro_clk));
    ro_ring #(.STAGES(STAGES), .SEED(11), .SIM_PPM(SIM_REF_PPM)) u_ring_ref (.en(en_ref_r), .ro(ref_clk));

    // REF: nur ein 4-Bit-Teiler (ro/16 fuer den Zaehler)
    reg [3:0] ref_div = 4'd0;
    always @(posedge ref_clk) ref_div <= ref_div + 4'd1;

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
    (* ASYNC_REG = "TRUE" *) reg [1:0] fr_sync;
    always @(posedge clk) begin
        sa1 <= async_q;  sa2 <= sa1;
        sb1 <= async_b;  sb2 <= sb1;
        f_sync <= {f_sync[0], ro_div[3]};
        r_sync <= {r_sync[0], ro_div[0]};
        fr_sync <= {fr_sync[0], ref_div[3]};
    end

    assign sync_lvl = one_ff ? sa1 : sa2;
    wire dis = sa2 ^ sb2;

    reg        lvl_prev, f_prev, fr_prev, dis_tgl, have_b0, b0;
    reg        meas_r;
    reg [31:0] fr_acc;
    wire       fr_rise   = fr_sync[1] & ~fr_prev;
    wire [31:0] m_mask   = (32'd1 << meas_exp) - 32'd1;
    wire       gate_end;
    wire       meas_next = gate_end ? (((gate_cnt + 32'd1) & m_mask) == 32'd0) : meas_r;
    assign     meas_now  = meas_r;
    reg [26:0] gate;
    reg [31:0] f_acc;
    reg [16:0] ms_left, ms_div;
    reg [15:0] r_div;
    wire       f_rise = f_sync[1] & ~f_prev;
    wire       edge_e = sync_lvl ^ lvl_prev;
    wire [15:0] r_lim = (16'd1 << rng_exp) - 16'd1;
    wire       r_tick = (r_div == 16'd0);
    assign     gate_end = (gate == GATE_CYC - 1);

    // Ring-Freigaben als FF (glitchfrei), wechseln genau mit dem Torwechsel
    always @(posedge clk) begin
        en_dut_r <= dut_dc ? meas_next : ro_en;
        en_ref_r <= ref_cont | (ref_burst & meas_next);
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            lvl_prev <= 1'b0; f_prev <= 1'b0; fr_prev <= 1'b0; dis_tgl <= 1'b0;
            meas_r <= 1'b1; fr_acc <= 32'd0; ref_cnt <= 32'd0; gate_cnt <= 32'd0;
            s_dut <= 32'd0; s_ref <= 32'd0; s_seq <= 32'd0;
            gate <= 27'd0; f_acc <= 32'd0; freq_cnt <= 32'd0; freq_valid <= 1'b0;
            cdc_cnt <= 32'd0; dis_cnt <= 32'd0; win_busy <= 1'b0; win_done <= 1'b0;
            ms_left <= 17'd0; ms_div <= 17'd0;
            r_div <= 16'd0; have_b0 <= 1'b0; b0 <= 1'b0;
            rng_data <= 32'd0; rng_cnt <= 32'd0; rng_raw <= 32'd0;
        end else begin
            lvl_prev <= sync_lvl;
            f_prev   <= f_sync[1];
            fr_prev  <= fr_sync[1];

            // Frequenzzaehler: Torzeit GATE_CYC, Ergebnis am Ende jeder Torzeit
            if (gate_end) begin
                gate <= 27'd0; freq_cnt <= f_acc + f_rise; f_acc <= 32'd0; freq_valid <= 1'b1;
                ref_cnt <= fr_acc + fr_rise; fr_acc <= 32'd0;
                gate_cnt <= gate_cnt + 32'd1;
                meas_r   <= meas_next;
                if (meas_r) begin   // die eben beendete Torzeit war ein Messtor
                    s_dut <= f_acc + f_rise; s_ref <= fr_acc + fr_rise; s_seq <= s_seq + 32'd1;
                end
            end else begin
                gate <= gate + 27'd1; f_acc <= f_acc + f_rise; fr_acc <= fr_acc + fr_rise;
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
    // [8] dut_dc [9] ref_burst [10] ref_cont [11] heat_on (Messtor bewusst nicht: 1 Event/s)
    assign status_word = {4'd0, heat_on, ref_cont, ref_burst, dut_dc, win_done, rng_en, dis_tgl, freq_valid, one_ff, win_busy,
                          log_lvl & sync_lvl, ro_en};

    // ---- Logikanalysator-Ausgaenge (J13) --------------------------------
    // REF-Teiler als Ripple-Stufe an ref_div[3]: keine Zusatzlast am
    // Ringnetz ref_clk, DUT/REF-Symmetrie bleibt erhalten.
    reg [5:0] ref_hi = 6'd0;                    // ref_hi[5] = REF / 1024
    always @(posedge ref_div[3]) ref_hi <= ref_hi + 6'd1;

    wire clk_fwd;                               // Takt sauber an den Pin
`ifdef SYNTHESIS
    ODDR #(.DDR_CLK_EDGE("SAME_EDGE"), .INIT(1'b0), .SRTYPE("SYNC")) u_oddr_clk (
        .Q(clk_fwd), .C(clk), .CE(1'b1), .D1(1'b1), .D2(1'b0), .R(1'b0), .S(1'b0));
`else
    assign clk_fwd = clk;
`endif

    assign la = { win_busy,    // [7] J13-8
                  heat_on,     // [6] J13-6
                  meas_now,    // [5] J13-4
                  ref_hi[5],   // [4] J13-2  REF / 1024
                  ro_div[9],   // [3] J13-7  DUT / 1024
                  clk_fwd,     // [2] J13-5  100 MHz
                  sync_lvl,    // [1] J13-3  nach Synchronisierer
                  async_q };   // [0] J13-1  asynchroner Eingang

endmodule
