`timescale 1ns / 1ps

module sr_latch_core #(
    parameter integer SIM_MODE = 0
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        soft_reset,
    input  wire        clear_cnt,

    input  wire [1:0]  mode,          // 0=NOR, 1=NAND, 2=Gated SR
    input  wire [1:0]  race_policy,   // 0=Q0, 1=Q1, 2=LFSR
    input  wire        s_in,
    input  wire        r_in,
    input  wire        en_in,

    input  wire        bounce_trig,
    input  wire        bounce_target, // 0=S, 1=R

    output reg         q,
    output reg         q_n,
    output reg         q_prev,
    output reg         invalid,
    output reg         race_flag,
    output reg         changed,
    output reg  [2:0]  last_op,
    output wire        bounce_active,
    output wire        s_eff,
    output wire        r_eff,
    output wire        en_eff,
    output reg  [15:0] event_seq,
    output reg  [31:0] change_cnt,
    output reg  [31:0] invalid_cnt,
    output reg  [31:0] race_cnt
);

    localparam [2:0] OP_INIT    = 3'd0;
    localparam [2:0] OP_HOLD    = 3'd1;
    localparam [2:0] OP_SET     = 3'd2;
    localparam [2:0] OP_RESET   = 3'd3;
    localparam [2:0] OP_INVALID = 3'd4;
    localparam [2:0] OP_RACE    = 3'd5;
    localparam [2:0] OP_LOCKED  = 3'd6;

    // 125 ms pro Prellschritt @ 100 MHz (1 s gesamt fuer Live-Waveform), 4 Takte in SIM_MODE
    localparam [23:0] BOUNCE_DIV     = (SIM_MODE != 0) ? 24'd3 : 24'd12_499_999;
    // Bit 0 zuerst: 1, 0, 1, 0, 1, 1, 1, 0
    localparam [7:0]  BOUNCE_PATTERN = 8'b0111_0101;

    reg [15:0] lfsr;
    reg        b_active;
    reg        b_target_lat;
    reg [2:0]  b_idx;
    reg [23:0] b_div_cnt;

    wire b_bit = BOUNCE_PATTERN[b_idx];
    wire is_nand   = (mode == 2'd1);
    wire is_gated  = (mode == 2'd2);
    wire is_dlatch = (mode == 2'd3);

    assign bounce_active = b_active;
    assign en_eff        = (is_gated || is_dlatch) ? en_in : 1'b1;

    // Effektive Eingaenge inkl. optionalem Prellburst
    assign s_eff = b_active
        ? (b_target_lat == 1'b0 ? (is_nand ? ~b_bit : b_bit) : (is_nand ? 1'b1 : 1'b0))
        : s_in;

    assign r_eff = b_active
        ? (b_target_lat == 1'b1 ? (is_nand ? ~b_bit : b_bit) : (is_nand ? 1'b1 : 1'b0))
        : r_in;

    // Normierte interne Anforderungssignale
    wire gate_en = (is_gated || is_dlatch) ? en_in : 1'b1;
    wire set_req = is_nand ? ~s_eff : (gate_en & s_eff);
    wire rst_req = is_nand ? ~r_eff : (gate_en & (is_dlatch ? ~s_eff : r_eff));

    // Aufloesung nach Race-Condition
    wire race_q_next = (race_policy == 2'd1) ? 1'b1 :
                       (race_policy == 2'd2) ? lfsr[0] : 1'b0;

    // Verbotener Ausgangspegel: NOR -> (0,0), NAND & 4-NAND Gated SR -> (1,1)
    wire inv_out_level = (is_nand || (is_gated || is_dlatch)) ? 1'b1 : 1'b0;

    always @(posedge clk) begin
        if (!rst_n) begin
            lfsr         <= 16'hACE1;
            b_active     <= 1'b0;
            b_target_lat <= 1'b0;
            b_idx        <= 3'd0;
            b_div_cnt    <= 24'd0;

            q            <= 1'b0;
            q_n          <= 1'b1;
            q_prev       <= 1'b0;
            invalid      <= 1'b0;
            race_flag    <= 1'b0;
            changed      <= 1'b0;
            last_op      <= OP_INIT;
            event_seq    <= 16'd0;
            change_cnt   <= 32'd0;
            invalid_cnt  <= 32'd0;
            race_cnt     <= 32'd0;
        end else begin
            // 16-Bit Maximal-LFSR laeuft kontinuierlich fuer Race-Zufallspolitik
            lfsr <= {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};

            if (clear_cnt) begin
                change_cnt  <= 32'd0;
                invalid_cnt <= 32'd0;
                race_cnt    <= 32'd0;
            end

            if (soft_reset) begin
                b_active  <= 1'b0;
                b_idx     <= 3'd0;
                b_div_cnt <= 24'd0;
                q         <= 1'b0;
                q_n       <= 1'b1;
                q_prev    <= 1'b0;
                invalid   <= 1'b0;
                race_flag <= 1'b0;
                changed   <= 1'b0;
                last_op   <= OP_INIT;
                event_seq <= event_seq + 16'd1;
            end else begin
                // Prellgenerator steuern
                if (bounce_trig) begin
                    b_active     <= 1'b1;
                    b_target_lat <= bounce_target;
                    b_idx        <= 3'd0;
                    b_div_cnt    <= 24'd0;
                end else if (b_active) begin
                    if (b_div_cnt == BOUNCE_DIV) begin
                        b_div_cnt <= 24'd0;
                        if (b_idx == 3'd7) begin
                            b_active <= 1'b0;
                            b_idx    <= 3'd0;
                        end else begin
                            b_idx <= b_idx + 3'd1;
                        end
                    end else begin
                        b_div_cnt <= b_div_cnt + 24'd1;
                    end
                end

                // Kernlogik SR-Latch
                if (!gate_en) begin
                    // Gated-SR mit EN=0
                    if (invalid) begin
                        // Uebergang aus verbotenem Zustand via EN=0 -> Race-Condition
                        invalid   <= 1'b0;
                        race_flag <= 1'b1;
                        q_prev    <= q;
                        q         <= race_q_next;
                        q_n       <= ~race_q_next;
                        last_op   <= OP_RACE;
                        event_seq <= event_seq + 16'd1;
                        if (!clear_cnt) begin
                            race_cnt <= race_cnt + 32'd1;
                            if (race_q_next != q)
                                change_cnt <= change_cnt + 32'd1;
                        end
                        changed <= (race_q_next != q);
                    end else if (!race_flag) begin
                        last_op <= OP_LOCKED;
                    end
                end else if (set_req && rst_req) begin
                    // Verbotener Zustand
                    invalid   <= 1'b1;
                    race_flag <= 1'b0;
                    q         <= inv_out_level;
                    q_n       <= inv_out_level;
                    last_op   <= OP_INVALID;
                    if (!invalid) begin
                        q_prev    <= q;
                        changed   <= (inv_out_level != q);
                        event_seq <= event_seq + 16'd1;
                        if (!clear_cnt)
                            invalid_cnt <= invalid_cnt + 32'd1;
                    end
                end else if (set_req && !rst_req) begin
                    // SET
                    invalid   <= 1'b0;
                    race_flag <= 1'b0;
                    q         <= 1'b1;
                    q_n       <= 1'b0;
                    last_op   <= OP_SET;
                    if (q != 1'b1 || invalid) begin
                        q_prev    <= q;
                        changed   <= 1'b1;
                        event_seq <= event_seq + 16'd1;
                        if (!clear_cnt)
                            change_cnt <= change_cnt + 32'd1;
                    end else begin
                        changed <= 1'b0;
                    end
                end else if (!set_req && rst_req) begin
                    // RESET
                    invalid   <= 1'b0;
                    race_flag <= 1'b0;
                    q         <= 1'b0;
                    q_n       <= 1'b1;
                    last_op   <= OP_RESET;
                    if (q != 1'b0 || invalid) begin
                        q_prev    <= q;
                        changed   <= 1'b1;
                        event_seq <= event_seq + 16'd1;
                        if (!clear_cnt)
                            change_cnt <= change_cnt + 32'd1;
                    end else begin
                        changed <= 1'b0;
                    end
                end else begin
                    // HOLD — bzw. RACE bei direktem Uebergang aus INVALID
                    if (invalid) begin
                        invalid   <= 1'b0;
                        race_flag <= 1'b1;
                        q_prev    <= q;
                        q         <= race_q_next;
                        q_n       <= ~race_q_next;
                        last_op   <= OP_RACE;
                        event_seq <= event_seq + 16'd1;
                        if (!clear_cnt) begin
                            race_cnt <= race_cnt + 32'd1;
                            if (race_q_next != q)
                                change_cnt <= change_cnt + 32'd1;
                        end
                        changed <= (race_q_next != q);
                    end else begin
                        q_n <= ~q;
                        if (!race_flag && last_op != OP_INIT)
                            last_op <= OP_HOLD;
                    end
                end
            end
        end
    end

endmodule
