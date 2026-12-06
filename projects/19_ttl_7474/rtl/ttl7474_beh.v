`timescale 1ns / 1ps
// ttl7474_beh.v - Verhaltensmodell einer 7474-Haelfte (aus dem alten Kern 19)
// Q laedt D an der steigenden CP-Flanke; PRE_n/CLR_n wirken sofort (kombinatorisch).
// PRE_n=CLR_n=0: Q = /Q = 1; beim Loslassen gewinnt der zuletzt aktive Eingang,
// gleichzeitig losgelassen gewinnt CLR (deterministisch, anders als der Chip).
// Setup/Hold als Fenster in Takten; Verletzung -> Wert nach Policy
// (0 = Q halten, 1 = 0, 2 = 1, 3 = Zufall aus rnd).
module ttl7474_beh (
    input  wire       clk,
    input  wire       rst,        // synchron, aktiv high
    input  wire       d,
    input  wire       cp,
    input  wire       pre_n,
    input  wire       clr_n,
    input  wire [1:0] policy,
    input  wire [3:0] setup_win,
    input  wire [3:0] hold_win,
    input  wire       rnd,
    output wire       q,
    output wire       q_n,
    output wire       viol_su,
    output wire       viol_ho
);
    reg       q_s, d_prev, cp_prev, hold_armed;
    reg [7:0] d_age, clk_age;    // Takte seit D-Wechsel / Flanke, FF = alt

    wire async_on = !pre_n || !clr_n;
    wire cp_edge  = cp && !cp_prev && !async_on;
    wire d_chg    = (d != d_prev);
    wire [7:0] age_now = d_chg ? 8'd0 : d_age;
    assign viol_su = cp_edge && (setup_win != 4'd0) && (age_now < {4'd0, setup_win});
    assign viol_ho = hold_armed && !async_on && d_chg && (clk_age <= {4'd0, hold_win});
    wire v_val = (policy == 2'd1) ? 1'b0 : (policy == 2'd2) ? 1'b1 :
                 (policy == 2'd3) ? rnd : q_s;

    reg q_nxt;
    always @(*) begin
        q_nxt = q_s;
        if (!clr_n)       q_nxt = 1'b0;
        else if (!pre_n)  q_nxt = 1'b1;
        else if (viol_ho) q_nxt = v_val;
        else if (cp_edge) q_nxt = viol_su ? v_val : d;
    end

    assign q   = !pre_n ? 1'b1 : !clr_n ? 1'b0 : q_s;
    assign q_n = !clr_n ? 1'b1 : !pre_n ? 1'b0 : ~q_s;

    always @(posedge clk) begin
        if (rst) begin
            q_s <= 1'b0; d_prev <= 1'b0; cp_prev <= 1'b0; hold_armed <= 1'b0;
            d_age <= 8'hFF; clk_age <= 8'hFF;
        end else begin
            q_s <= q_nxt; d_prev <= d; cp_prev <= cp;
            if (d_chg) d_age <= 8'd1;
            else if (d_age != 8'hFF) d_age <= d_age + 8'd1;
            if (cp_edge) begin
                clk_age <= 8'd1;
                hold_armed <= (hold_win != 4'd0) && !viol_su;
            end else begin
                if (clk_age != 8'hFF) clk_age <= clk_age + 8'd1;
                if (viol_ho || (clk_age >= {4'd0, hold_win})) hold_armed <= 1'b0;
            end
        end
    end
endmodule
