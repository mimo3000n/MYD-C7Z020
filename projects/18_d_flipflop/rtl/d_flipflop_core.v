`timescale 1ns / 1ps
// d_flipflop_core.v - HW 0x1802_0000
// Alles synchron zu clk (100 MHz). Der logische Takt CLK (en_in) wirkt nur
// ueber clk_edge (steigende Flanke oder step_clk) als Enable.
// Q stammt aus zwei FFs: q_fdre (synchron) und q_fdce (async CLR aus dem
// Register clr_r). Beide laden dasselbe q_nxt, die Ausgabe waehlt per Modus.
module d_flipflop_core #(
    parameter integer SIM_MODE = 0
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        soft_reset,
    input  wire        clear_cnt,
    input  wire        step_clk,
    input  wire        bounce_trig,
    input  wire [1:0]  mode,
    input  wire [1:0]  viol_policy,
    input  wire        async_rst_sel,
    input  wire        ce_en,
    input  wire        d_in,
    input  wire        en_in,
    input  wire        rst_in,
    input  wire        bounce_target,
    input  wire [3:0]  setup_win,
    input  wire [3:0]  hold_win,
    input  wire        stim_arm,     // W1P: Stimulus starten
    input  wire [7:0]  stim_offset,  // t_D - t_Flanke in Takten (signed)
    input  wire        stim_d,       // D-Zielwert
    output wire        q,
    output wire        q_n,
    output reg         master_q,
    output reg         slave_q,
    output reg         viol_flag,
    output reg         cdc_flag,
    output reg         changed,
    output reg  [31:0] viol_cnt,
    output reg  [31:0] cdc_cnt,
    output reg  [31:0] change_cnt,
    output wire [15:0] status_word,
    output reg         stim_busy,
    output reg         stim_done,
    output reg         stim_su,      // Setup-Verletzung im letzten Stimulus
    output reg         stim_ho,      // Hold-Verletzung im letzten Stimulus
    output reg         stim_q        // Q am Ende des Stimulus
);
    localparam [23:0] BOUNCE_DIV_MAX = (SIM_MODE != 0) ? 24'd3 : 24'd12_499_999;
    localparam [7:0]  BOUNCE_PATTERN = 8'b0111_0101;

    (* ASYNC_REG = "TRUE" *) reg [1:0] d_sync;
    (* ASYNC_REG = "TRUE" *) reg [1:0] en_sync;
    (* ASYNC_REG = "TRUE" *) reg [1:0] rst_sync;

    reg        en_prev, d_prev, d_in_prev, q_prev;
    reg        viol_tgl;    // kippt bei jeder Setup/Hold-Verletzung (nur rst_n)
    reg        cdc_tgl;     // kippt bei jedem Wechsel von d_in (nur rst_n)
    reg [7:0]  d_age;       // Takte seit letztem Wechsel von d_eff (FF = alt)
    reg [7:0]  clk_age;     // Takte seit letzter aktiver Flanke (FF = alt)
    reg        hold_armed;  // Hold-Fenster offen, noch keine Verletzung
    reg [15:0] lfsr;
    reg [23:0] bounce_div;
    reg [3:0]  bounce_idx;
    reg        bounce_active;
    reg        clr_r;       // async CLR fuer q_fdce, kommt aus einem FF
    reg        q_fdre;
    reg        q_fdce;

    // Stimulus-Generator: uebernimmt D und CLK hinter dem Synchronisierer
    localparam [8:0] ST_SETTLE = 9'd32, ST_POST = 9'd32;
    reg [1:0]  st_state;    // 0 idle, 1 PRE (D stabil, CLK=0), 2 RUN
    reg [8:0]  st_t, st_td, st_te, st_end;
    reg        st_dv, st_clk, st_dtgt;
    wire       stim_act = (st_state != 2'd0);
    wire [8:0] off_abs  = stim_offset[7] ? {1'b0, (~stim_offset + 8'd1)} : {1'b0, stim_offset};

    wire d_cdc   = stim_act ? st_dv  : d_sync[1];
    wire en_cdc  = stim_act ? st_clk : en_sync[1];
    wire rst_cdc = rst_sync[1];
    wire bounce_bit = BOUNCE_PATTERN[bounce_idx[2:0]];
    // Stimulus hat Vorrang: ein laufendes Prellen wirkt waehrend des Stimulus nicht (laeuft aber weiter)
    wire bounce_eff = bounce_active && !stim_act;
    wire d_eff   = (bounce_eff && !bounce_target) ? bounce_bit : d_cdc;
    wire rst_eff = (bounce_eff &&  bounce_target) ? bounce_bit : rst_cdc;

    wire use_fdce = (mode == 2'd3) && async_rst_sel;
    assign q   = use_fdce ? q_fdce : q_fdre;
    assign q_n = ~q;

    // Flanke des logischen Takts; aktiv = darf Q laden
    wire clk_edge    = step_clk || (en_cdc && !en_prev);
    wire edge_active = clk_edge && ((mode == 2'd1) || (ce_en && mode[1]));

    // Setup: D-Wechsel weniger als setup_win Takte vor/an der Flanke
    wire d_chg    = (d_eff != d_prev);
    wire [7:0] age_now = d_chg ? 8'd0 : d_age;
    wire viol_su  = edge_active && (setup_win != 4'd0) &&
                    (age_now < {4'd0, setup_win});
    // Hold: D-Wechsel 1..hold_win Takte nach der Flanke, einmal pro Flanke
    wire viol_ho  = hold_armed && d_chg && (clk_age <= {4'd0, hold_win});
    wire viol_now = viol_su || viol_ho;

    // Policy: 0 = Q halten, 1 = 0, 2 = 1, 3 = LFSR
    wire viol_val = (viol_policy == 2'd1) ? 1'b0 :
                    (viol_policy == 2'd2) ? 1'b1 :
                    (viol_policy == 2'd3) ? lfsr[0] : q;

    // Naechster Q-Wert (fuer beide FFs gleich)
    reg q_nxt;
    always @(*) begin
        q_nxt = q;
        case (mode)
            2'd0: if (en_cdc || bounce_eff) q_nxt = d_eff;       // D-Latch
            2'd1: if (clk_edge) q_nxt = viol_su ? viol_val : master_q;
            default: begin                                      // FDRE / FDCE
                if (clk_edge && rst_eff && !use_fdce) q_nxt = 1'b0;  // R vor CE
                else if (edge_active) q_nxt = viol_su ? viol_val : d_eff;
            end
        endcase
        if (viol_ho && (mode != 2'd0)) q_nxt = viol_val;        // Hold-Verletzung
    end

    // [9]/[10]: Toggle-Bits -> jedes Event zeigt, ob es selbst eine Verletzung/CDC-Aenderung war
    assign status_word = {5'd0, cdc_tgl, viol_tgl, cdc_flag, viol_flag, changed, slave_q, master_q, mode, q_n, q};

    // FDCE: einziges FF mit asynchronem Reset, CLR direkt aus Register
    always @(posedge clk or posedge clr_r) begin
        if (clr_r)                     q_fdce <= 1'b0;
        else if (!rst_n || soft_reset) q_fdce <= 1'b0;
        else                           q_fdce <= q_nxt;
    end

    // FDRE und gesamte restliche Logik: rein synchron
    always @(posedge clk) begin
        if (!rst_n || soft_reset) begin
            q_fdre <= 1'b0; master_q <= 1'b0; slave_q <= 1'b0; clr_r <= 1'b0;
            en_prev <= 1'b0; d_prev <= 1'b0; q_prev <= 1'b0;
            d_age <= 8'hFF; clk_age <= 8'hFF; hold_armed <= 1'b0;
            bounce_div <= 24'd0; bounce_idx <= 4'd0; bounce_active <= 1'b0;
            viol_flag <= 1'b0; cdc_flag <= 1'b0; changed <= 1'b0;
            st_state <= 2'd0; st_t <= 9'd0; st_td <= 9'd0; st_te <= 9'd0; st_end <= 9'd0;
            st_dv <= 1'b0; st_clk <= 1'b0; st_dtgt <= 1'b0;
            stim_busy <= 1'b0; stim_done <= 1'b0; stim_su <= 1'b0; stim_ho <= 1'b0; stim_q <= 1'b0;
        end else begin
            q_fdre  <= q_nxt;
            clr_r   <= use_fdce && rst_eff;
            en_prev <= en_cdc;
            d_prev  <= d_eff;
            q_prev  <= q;
            changed <= (q != q_prev);

            if (d_chg) d_age <= 8'd1;
            else if (d_age != 8'hFF) d_age <= d_age + 8'd1;

            if (edge_active) begin
                clk_age <= 8'd1;
                hold_armed <= (hold_win != 4'd0) && !viol_su;
            end else begin
                if (clk_age != 8'hFF) clk_age <= clk_age + 8'd1;
                if (viol_ho || (clk_age >= {4'd0, hold_win})) hold_armed <= 1'b0;
            end

            // Master-Slave: Master transparent bei CLK=0, Slave an der Flanke
            if (mode == 2'd1) begin
                if (!en_cdc) master_q <= d_eff;
                if (clk_edge) slave_q <= q_nxt;
            end else begin
                master_q <= d_eff;
                slave_q  <= q;
            end

            if (bounce_trig) begin
                bounce_active <= 1'b1; bounce_idx <= 4'd0; bounce_div <= 24'd0;
            end else if (bounce_active) begin
                if (bounce_div >= BOUNCE_DIV_MAX) begin
                    bounce_div <= 24'd0;
                    if (bounce_idx == 4'd7) begin bounce_active <= 1'b0; bounce_idx <= 4'd0; end
                    else bounce_idx <= bounce_idx + 4'd1;
                end else bounce_div <= bounce_div + 24'd1;
            end

            // Stimulus: PRE 32 Takte, dann D bei st_td und Flanke bei st_te, POST 32 Takte
            case (st_state)
                2'd0: if (stim_arm) begin
                    st_dtgt <= stim_d; st_dv <= ~stim_d; st_clk <= 1'b0; st_t <= 9'd0;
                    st_td  <= stim_offset[7] ? 9'd0 : off_abs;
                    st_te  <= stim_offset[7] ? off_abs : 9'd0;
                    st_end <= off_abs + ST_POST;
                    stim_busy <= 1'b1; stim_done <= 1'b0; stim_su <= 1'b0; stim_ho <= 1'b0;
                    st_state <= 2'd1;
                end
                2'd1: if (st_t == ST_SETTLE - 9'd1) begin st_t <= 9'd0; st_state <= 2'd2; end
                      else st_t <= st_t + 9'd1;
                default: begin
                    st_t <= st_t + 9'd1;
                    if (st_t == st_td) st_dv  <= st_dtgt;
                    if (st_t == st_te) st_clk <= 1'b1;
                    if (viol_su) stim_su <= 1'b1;
                    if (viol_ho) stim_ho <= 1'b1;
                    if (st_t == st_end) begin
                        st_state <= 2'd0; stim_busy <= 1'b0; stim_done <= 1'b1; stim_q <= q;
                    end
                end
            endcase

            if (viol_now) viol_flag <= 1'b1;
            if (d_in != d_in_prev && !step_clk) cdc_flag <= 1'b1;
            if (clear_cnt) begin viol_flag <= 1'b0; cdc_flag <= 1'b0; end
        end
    end

    // Synchronisierer, LFSR und Zaehler: nur rst_n, laufen immer weiter
    always @(posedge clk) begin
        if (!rst_n) begin
            d_sync <= 2'b00; en_sync <= 2'b00; rst_sync <= 2'b00;
            d_in_prev <= 1'b0; lfsr <= 16'hACE1;
            viol_tgl <= 1'b0; cdc_tgl <= 1'b0;
            viol_cnt <= 32'd0; cdc_cnt <= 32'd0; change_cnt <= 32'd0;
        end else begin
            d_sync   <= {d_sync[0], d_in};
            en_sync  <= {en_sync[0], en_in};
            rst_sync <= {rst_sync[0], rst_in};
            d_in_prev <= d_in;
            lfsr <= {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};
            if (viol_now && !soft_reset) viol_tgl <= ~viol_tgl;  // unabhaengig von clear_cnt
            if (d_in != d_in_prev && !step_clk) cdc_tgl <= ~cdc_tgl;
            if (clear_cnt) begin
                viol_cnt <= 32'd0; cdc_cnt <= 32'd0; change_cnt <= 32'd0;
            end else begin
                if (viol_now && !soft_reset) viol_cnt <= viol_cnt + 32'd1;
                if (d_in != d_in_prev && !step_clk) cdc_cnt <= cdc_cnt + 32'd1;
                if (q != q_prev && !soft_reset) change_cnt <= change_cnt + 32'd1;
            end
        end
    end
endmodule
