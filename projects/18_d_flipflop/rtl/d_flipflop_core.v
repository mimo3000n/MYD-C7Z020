`timescale 1ns / 1ps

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
    output reg         q,
    output wire        q_n,
    output reg         master_q,
    output reg         slave_q,
    output reg         viol_flag,
    output reg         cdc_flag,
    output reg         changed,
    output reg  [31:0] viol_cnt,
    output reg  [31:0] cdc_cnt,
    output reg  [31:0] change_cnt,
    output wire [15:0] status_word
);
    localparam [23:0] BOUNCE_DIV_MAX = (SIM_MODE != 0) ? 24'd3 : 24'd12_499_999;
    localparam [7:0]  BOUNCE_PATTERN = 8'b0111_0101;

    (* ASYNC_REG = "TRUE" *) reg [1:0] d_sync;
    (* ASYNC_REG = "TRUE" *) reg [1:0] en_sync;
    (* ASYNC_REG = "TRUE" *) reg [1:0] rst_sync;

    reg        d_prev, en_prev, d_in_prev, q_prev;
    reg [7:0]  d_chg_age, d_in_chg_age, clk_age;
    reg [15:0] lfsr;
    reg [23:0] bounce_div;
    reg [3:0]  bounce_idx;
    reg        bounce_active;

    wire d_cdc      = d_sync[1];
    wire en_cdc     = en_sync[1];
    wire rst_cdc    = rst_sync[1];
    wire bounce_bit = BOUNCE_PATTERN[bounce_idx];
    wire d_eff      = (bounce_active && !bounce_target) ? bounce_bit : d_cdc;
    wire rst_eff    = (bounce_active &&  bounce_target) ? bounce_bit : rst_cdc;

    wire clk_edge   = step_clk || (en_cdc && !en_prev);
    wire ce_ok      = (mode == 2'd0) ? en_cdc :
                      (mode == 2'd1) ? (clk_edge || en_cdc) :
                      (ce_en && (clk_edge || en_cdc));

    wire d_chg_now  = (d_cdc != d_prev) || (d_in != d_in_prev);
    wire win_active = (setup_win != 4'd0) || (hold_win != 4'd0);
    wire in_hold    = (hold_win != 4'd0) && (clk_age != 8'd0) &&
                      ({4'd0, clk_age} <= {4'd0, hold_win}) && d_chg_now;
    wire in_setup   = (setup_win != 4'd0) && (
                      (clk_edge && (d_chg_now ||
                        ((d_chg_age != 8'd0) && ({4'd0, d_chg_age} <= {4'd0, setup_win})) ||
                        ((d_in_chg_age != 8'd0) && ({4'd0, d_in_chg_age} <= {4'd0, setup_win})))) ||
                      (d_chg_now && ((clk_age != 8'd0) && ({4'd0, clk_age} <= {4'd0, setup_win})))
                    );
    wire viol_now   = (mode != 2'd0) && (in_setup || in_hold || (win_active && ce_en && d_chg_now));
    wire async_d_ev = (!step_clk) && (d_in != d_in_prev);

    // Verletzungs-Policy: 0 = alten Wert halten (q), 1 = 0, 2 = 1, 3 = 16-Bit LFSR
    wire viol_val   = (viol_policy == 2'd1) ? 1'b0 :
                      (viol_policy == 2'd2) ? 1'b1 :
                      (viol_policy == 2'd3) ? lfsr[0] : q;

    wire hard_rst   = (!rst_n) || soft_reset;
    wire fdce_async = (mode == 2'd3) && async_rst_sel && rst_eff;

    assign q_n = ~q;
    assign status_word = {7'd0, cdc_flag, viol_flag, changed, slave_q, master_q, mode, q_n, q};

    always @(posedge clk or negedge rst_n or posedge fdce_async) begin
        if (!rst_n) begin
            d_sync <= 2'b00; en_sync <= 2'b00; rst_sync <= 2'b00;
            d_prev <= 1'b0; en_prev <= 1'b0; d_in_prev <= 1'b0; q_prev <= 1'b0;
            d_chg_age <= 8'd0; d_in_chg_age <= 8'd0; clk_age <= 8'd0;
            lfsr <= 16'hACE1; bounce_div <= 24'd0; bounce_idx <= 4'd0; bounce_active <= 1'b0;
            master_q <= 1'b0; slave_q <= 1'b0; q <= 1'b0;
            viol_flag <= 1'b0; cdc_flag <= 1'b0; changed <= 1'b0;
            viol_cnt <= 32'd0; cdc_cnt <= 32'd0; change_cnt <= 32'd0;
        end else if (fdce_async && !hard_rst) begin
            q <= 1'b0; slave_q <= 1'b0;
        end else begin
            d_sync <= {d_sync[0], d_in};
            en_sync <= {en_sync[0], en_in};
            rst_sync <= {rst_sync[0], rst_in};
            d_in_prev <= d_in;

            if (soft_reset) begin
                d_prev <= 1'b0; en_prev <= 1'b0; q_prev <= 1'b0;
                d_chg_age <= 8'd0; d_in_chg_age <= 8'd0; clk_age <= 8'd0;
                bounce_div <= 24'd0; bounce_idx <= 4'd0; bounce_active <= 1'b0;
                master_q <= 1'b0; slave_q <= 1'b0; q <= 1'b0;
                viol_flag <= 1'b0; cdc_flag <= 1'b0; changed <= 1'b0;
            end else begin
                lfsr <= {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};
                d_prev <= d_cdc; en_prev <= en_cdc;

                if (d_cdc != d_prev) d_chg_age <= 8'd1;
                else if ((d_chg_age != 8'd0) && (d_chg_age != 8'hFF)) d_chg_age <= d_chg_age + 8'd1;

                if (d_in != d_in_prev) d_in_chg_age <= 8'd1;
                else if ((d_in_chg_age != 8'd0) && (d_in_chg_age != 8'hFF)) d_in_chg_age <= d_in_chg_age + 8'd1;

                if (clk_edge) clk_age <= 8'd1;
                else if ((clk_age != 8'd0) && (clk_age != 8'hFF)) clk_age <= clk_age + 8'd1;

                if (bounce_trig) begin
                    bounce_active <= 1'b1; bounce_idx <= 4'd0; bounce_div <= 24'd0;
                end else if (bounce_active) begin
                    if (bounce_div >= BOUNCE_DIV_MAX) begin
                        bounce_div <= 24'd0;
                        if (bounce_idx == 4'd7) begin bounce_active <= 1'b0; bounce_idx <= 4'd0; end
                        else bounce_idx <= bounce_idx + 4'd1;
                    end else bounce_div <= bounce_div + 24'd1;
                end

                if (clear_cnt) begin
                    viol_cnt <= 32'd0; cdc_cnt <= 32'd0; change_cnt <= 32'd0;
                    viol_flag <= 1'b0; cdc_flag <= 1'b0;
                end else begin
                    if (viol_now) begin viol_flag <= 1'b1; viol_cnt <= viol_cnt + 32'd1; end
                    if (async_d_ev) begin cdc_flag <= 1'b1; cdc_cnt <= cdc_cnt + 32'd1; end
                end

                q_prev <= q;
                case (mode)
                    2'd0: begin
                        if (en_cdc || bounce_active) q <= d_eff;
                        master_q <= d_eff; slave_q <= q;
                    end
                    2'd1: begin
                        if (!en_cdc) master_q <= d_eff;
                        if (clk_edge) begin slave_q <= master_q; q <= viol_now ? viol_val : master_q; end
                    end
                    2'd2: begin
                        if (ce_ok) begin
                            if (rst_eff) q <= 1'b0;
                            else if (viol_now) q <= viol_val;
                            else q <= d_eff;
                        end
                        master_q <= d_eff; slave_q <= q;
                    end
                    default: begin
                        if (!async_rst_sel && ce_ok && rst_eff) q <= 1'b0;
                        else if (ce_ok) q <= viol_now ? viol_val : d_eff;
                        master_q <= d_eff; slave_q <= q;
                    end
                endcase

                changed <= (q != q_prev);
                if (!clear_cnt && (q != q_prev)) change_cnt <= change_cnt + 32'd1;
            end
        end
    end
endmodule
