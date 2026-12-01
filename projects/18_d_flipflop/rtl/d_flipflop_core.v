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

    reg        d_prev;
    reg [15:0] lfsr;
    reg [23:0] bounce_div;
    reg [3:0]  bounce_idx;
    reg        bounce_active;
    reg [3:0]  edge_phase_cnt;
    reg        q_prev;

    wire d_cdc      = d_sync[1];
    wire en_cdc     = en_sync[1];
    wire rst_cdc    = rst_sync[1];

    wire bounce_bit = BOUNCE_PATTERN[bounce_idx];
    wire d_eff      = (bounce_active && !bounce_target) ? bounce_bit : d_cdc;
    wire rst_eff    = (bounce_active &&  bounce_target) ? bounce_bit : rst_cdc;
    wire clk_active = (!ce_en || en_cdc || step_clk);

    wire lfsr_bit   = lfsr[0];
    wire viol_val   = (viol_policy == 2'd1) ? 1'b0 :
                      (viol_policy == 2'd2) ? 1'b1 :
                      (viol_policy == 2'd3) ? lfsr_bit : 1'b0;

    wire in_setup_win = (setup_win != 4'd0) && (edge_phase_cnt >= (4'd15 - setup_win));
    wire in_hold_win  = (hold_win  != 4'd0) && (edge_phase_cnt <= hold_win);
    wire d_changed    = (d_cdc != d_prev);
    wire viol_cond    = clk_active && (in_setup_win || in_hold_win) && d_changed;
    wire cdc_cond     = (d_sync[1] != d_sync[0]) || (rst_sync[1] != rst_sync[0]);

    assign q_n = ~q;
    assign status_word = {
        7'd0,
        cdc_flag,
        viol_flag,
        changed,
        slave_q,
        master_q,
        mode,
        q_n,
        q
    };

    wire async_rst_pin = (!rst_n) || soft_reset || ((mode == 2'd3) && async_rst_sel && rst_eff);

    always @(posedge clk or posedge async_rst_pin) begin
        if (async_rst_pin) begin
            d_sync         <= 2'b00;
            en_sync        <= 2'b00;
            rst_sync       <= 2'b00;
            d_prev         <= 1'b0;
            lfsr           <= 16'hACE1;
            bounce_div     <= 24'd0;
            bounce_idx     <= 4'd0;
            bounce_active  <= 1'b0;
            edge_phase_cnt <= 4'd0;
            master_q       <= 1'b0;
            slave_q        <= 1'b0;
            q              <= 1'b0;
            q_prev         <= 1'b0;
            viol_flag      <= 1'b0;
            cdc_flag       <= 1'b0;
            changed        <= 1'b0;
            viol_cnt       <= 32'd0;
            cdc_cnt        <= 32'd0;
            change_cnt     <= 32'd0;
        end else begin
            d_sync         <= {d_sync[0], d_in};
            en_sync        <= {en_sync[0], en_in};
            rst_sync       <= {rst_sync[0], rst_in};
            d_prev         <= d_cdc;
            lfsr           <= {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};
            edge_phase_cnt <= edge_phase_cnt + 4'd1;

            if (bounce_trig) begin
                bounce_active <= 1'b1;
                bounce_idx    <= 4'd0;
                bounce_div    <= 24'd0;
            end else if (bounce_active) begin
                if (bounce_div >= BOUNCE_DIV_MAX) begin
                    bounce_div <= 24'd0;
                    if (bounce_idx == 4'd7) begin
                        bounce_active <= 1'b0;
                        bounce_idx    <= 4'd0;
                    end else begin
                        bounce_idx <= bounce_idx + 4'd1;
                    end
                end else begin
                    bounce_div <= bounce_div + 24'd1;
                end
            end

            if (clear_cnt) begin
                viol_cnt   <= 32'd0;
                cdc_cnt    <= 32'd0;
                change_cnt <= 32'd0;
                viol_flag  <= 1'b0;
                cdc_flag   <= 1'b0;
            end else begin
                if (viol_cond) begin
                    viol_flag <= 1'b1;
                    viol_cnt  <= viol_cnt + 32'd1;
                end
                if (cdc_cond) begin
                    cdc_flag <= 1'b1;
                    cdc_cnt  <= cdc_cnt + 32'd1;
                end
            end

            q_prev <= q;
            case (mode)
                2'd0: begin
                    if (en_cdc || bounce_active) begin
                        q <= viol_cond ? viol_val : d_eff;
                    end
                    master_q <= d_eff;
                    slave_q  <= q;
                end
                2'd1: begin
                    if (!en_cdc) begin
                        master_q <= d_eff;
                    end else begin
                        slave_q <= master_q;
                        if (viol_cond) begin
                            q <= viol_val;
                        end else if (edge_phase_cnt == 4'd1) begin
                            q <= master_q;
                        end
                    end
                end
                2'd2: begin
                    if (clk_active) begin
                        if (rst_eff) begin
                            q <= 1'b0;
                        end else if (viol_cond) begin
                            q <= viol_val;
                        end else begin
                            q <= d_eff;
                        end
                    end
                    master_q <= d_eff;
                    slave_q  <= q;
                end
                default: begin
                    if (clk_active) begin
                        if (!async_rst_sel && rst_eff) begin
                            q <= 1'b0;
                        end else if (viol_cond) begin
                            q <= viol_val;
                        end else begin
                            q <= d_eff;
                        end
                    end
                    master_q <= d_eff;
                    slave_q  <= q;
                end
            endcase

            changed <= (q != q_prev);
            if (!clear_cnt && (q != q_prev)) begin
                change_cnt <= change_cnt + 32'd1;
            end
        end
    end

endmodule
