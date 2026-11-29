`timescale 1ns / 1ps

module jk_counter_async #(
    parameter integer SIM_MODE = 0
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        clk_ce,
    input  wire        dir,
    input  wire [2:0]  tpd_sel,
    input  wire        sub_step,
    input  wire        load_en,
    input  wire [3:0]  load_val,
    input  wire        preset_all,
    input  wire        clear_all,
    output wire [3:0]  q,
    output wire [3:0]  q_n,
    output wire        ripple_busy,
    output wire [2:0]  tpd_pending,
    output reg  [3:0]  last_ff_ce,
    output wire        hop_pulse,
    output reg         glitch_pulse,
    output reg         overrun_pulse,
    output reg  [15:0] trace_hops,
    output reg  [2:0]  trace_hop_cnt,
    output reg  [3:0]  trace_start,
    output reg  [3:0]  trace_final,
    output wire        trace_had_glitch
);
    wire any_override = clear_all | preset_all | load_en;
    wire [3:0] override_val = clear_all  ? 4'h0 :
                              preset_all ? 4'hF : load_val;

    wire [3:0] ff_clear  = {4{clear_all}} | ({4{~preset_all & load_en}} & ~load_val);
    wire [3:0] ff_preset = {4{~clear_all}} & ({4{preset_all}} | ({4{load_en}} & load_val));
    wire [3:0] ff_invalid;

    reg [25:0] tpd_cycles;
    always @(*) begin
        if (SIM_MODE != 0) begin
            case (tpd_sel)
                3'd0:    tpd_cycles = 26'd1;
                3'd1:    tpd_cycles = 26'd2;
                3'd2:    tpd_cycles = 26'd4;
                3'd3:    tpd_cycles = 26'd6;
                3'd4:    tpd_cycles = 26'd8;
                3'd5:    tpd_cycles = 26'd12;
                3'd6:    tpd_cycles = 26'd16;
                default: tpd_cycles = 26'd1;
            endcase
        end else begin
            case (tpd_sel)
                3'd0:    tpd_cycles = 26'd1;
                3'd1:    tpd_cycles = 26'd10;
                3'd2:    tpd_cycles = 26'd1_000_000;
                3'd3:    tpd_cycles = 26'd5_000_000;
                3'd4:    tpd_cycles = 26'd15_000_000;
                3'd5:    tpd_cycles = 26'd30_000_000;
                3'd6:    tpd_cycles = 26'd50_000_000;
                default: tpd_cycles = 26'd1;
            endcase
        end
    end

    wire manual_tpd = (tpd_sel == 3'd7);

    reg [2:0]  tpd_active;
    reg [2:0]  ff_ce_reg;
    reg [25:0] tpd_cnt0;
    reg [25:0] tpd_cnt1;
    reg [25:0] tpd_cnt2;
    reg [3:0]  ff_ce_d;

    wire       ff0_ce    = clk_ce & ~any_override;
    wire [3:0] ff_ce_bus = {ff_ce_reg[2:0], ff0_ce};

    // Carry trigger on the toggling stage (dir=0: Q 1->0; dir=1: Q 0->1)
    wire [2:0] carry_trig;
    assign carry_trig[0] = ff_ce_bus[0] & (dir ? ~q[0] : q[0]);
    assign carry_trig[1] = ff_ce_bus[1] & (dir ? ~q[1] : q[1]);
    assign carry_trig[2] = ff_ce_bus[2] & (dir ? ~q[2] : q[2]);

    assign tpd_pending      = tpd_active | ff_ce_reg;
    assign ripple_busy      = |tpd_pending;
    assign hop_pulse        = |ff_ce_d;
    assign trace_had_glitch = (trace_hop_cnt > 3'd1);

    jk_flipflop_core u_ff0 (
        .clk(clk), .rst_n(rst_n), .clk_ce(ff_ce_bus[0]),
        .j(1'b1), .k(1'b1),
        .preset(ff_preset[0]), .clear(ff_clear[0]),
        .q(q[0]), .q_n(q_n[0]), .invalid(ff_invalid[0])
    );

    jk_flipflop_core u_ff1 (
        .clk(clk), .rst_n(rst_n), .clk_ce(ff_ce_bus[1]),
        .j(1'b1), .k(1'b1),
        .preset(ff_preset[1]), .clear(ff_clear[1]),
        .q(q[1]), .q_n(q_n[1]), .invalid(ff_invalid[1])
    );

    jk_flipflop_core u_ff2 (
        .clk(clk), .rst_n(rst_n), .clk_ce(ff_ce_bus[2]),
        .j(1'b1), .k(1'b1),
        .preset(ff_preset[2]), .clear(ff_clear[2]),
        .q(q[2]), .q_n(q_n[2]), .invalid(ff_invalid[2])
    );

    jk_flipflop_core u_ff3 (
        .clk(clk), .rst_n(rst_n), .clk_ce(ff_ce_bus[3]),
        .j(1'b1), .k(1'b1),
        .preset(ff_preset[3]), .clear(ff_clear[3]),
        .q(q[3]), .q_n(q_n[3]), .invalid(ff_invalid[3])
    );

    always @(posedge clk) begin
        if (!rst_n) begin
            tpd_active    <= 3'b000;
            ff_ce_reg     <= 3'b000;
            tpd_cnt0      <= 26'd0;
            tpd_cnt1      <= 26'd0;
            tpd_cnt2      <= 26'd0;
            ff_ce_d       <= 4'b0000;
            last_ff_ce    <= 4'b0000;
            glitch_pulse  <= 1'b0;
            overrun_pulse <= 1'b0;
            trace_hops    <= 16'h0000;
            trace_hop_cnt <= 3'd0;
            trace_start   <= 4'h0;
            trace_final   <= 4'h0;
        end else if (any_override) begin
            tpd_active    <= 3'b000;
            ff_ce_reg     <= 3'b000;
            tpd_cnt0      <= 26'd0;
            tpd_cnt1      <= 26'd0;
            tpd_cnt2      <= 26'd0;
            ff_ce_d       <= 4'b0000;
            last_ff_ce    <= 4'b0000;
            glitch_pulse  <= 1'b0;
            overrun_pulse <= 1'b0;
            trace_hops    <= 16'h0000;
            trace_hop_cnt <= 3'd0;
            trace_start   <= override_val;
            trace_final   <= override_val;
        end else begin
            // Default 1-cycle strobes
            ff_ce_reg     <= 3'b000;
            glitch_pulse  <= 1'b0;
            overrun_pulse <= (carry_trig[0] & (tpd_active[0] | ff_ce_reg[0])) |
                             (carry_trig[1] & (tpd_active[1] | ff_ce_reg[1])) |
                             (carry_trig[2] & (tpd_active[2] | ff_ce_reg[2]));

            // Stage 0 -> 1 delay
            if (carry_trig[0]) begin
                if (!manual_tpd && (tpd_cycles <= 26'd1)) begin
                    tpd_active[0] <= 1'b0;
                    ff_ce_reg[0]  <= 1'b1;
                end else begin
                    tpd_active[0] <= 1'b1;
                    tpd_cnt0      <= manual_tpd ? 26'd0 : (tpd_cycles - 26'd2);
                end
            end else if (tpd_active[0]) begin
                if (manual_tpd) begin
                    if (sub_step) begin
                        tpd_active[0] <= 1'b0;
                        ff_ce_reg[0]  <= 1'b1;
                    end
                end else if (tpd_cnt0 == 26'd0) begin
                    tpd_active[0] <= 1'b0;
                    ff_ce_reg[0]  <= 1'b1;
                end else begin
                    tpd_cnt0 <= tpd_cnt0 - 26'd1;
                end
            end

            // Stage 1 -> 2 delay
            if (carry_trig[1]) begin
                if (!manual_tpd && (tpd_cycles <= 26'd1)) begin
                    tpd_active[1] <= 1'b0;
                    ff_ce_reg[1]  <= 1'b1;
                end else begin
                    tpd_active[1] <= 1'b1;
                    tpd_cnt1      <= manual_tpd ? 26'd0 : (tpd_cycles - 26'd2);
                end
            end else if (tpd_active[1]) begin
                if (manual_tpd) begin
                    if (sub_step) begin
                        tpd_active[1] <= 1'b0;
                        ff_ce_reg[1]  <= 1'b1;
                    end
                end else if (tpd_cnt1 == 26'd0) begin
                    tpd_active[1] <= 1'b0;
                    ff_ce_reg[1]  <= 1'b1;
                end else begin
                    tpd_cnt1 <= tpd_cnt1 - 26'd1;
                end
            end

            // Stage 2 -> 3 delay
            if (carry_trig[2]) begin
                if (!manual_tpd && (tpd_cycles <= 26'd1)) begin
                    tpd_active[2] <= 1'b0;
                    ff_ce_reg[2]  <= 1'b1;
                end else begin
                    tpd_active[2] <= 1'b1;
                    tpd_cnt2      <= manual_tpd ? 26'd0 : (tpd_cycles - 26'd2);
                end
            end else if (tpd_active[2]) begin
                if (manual_tpd) begin
                    if (sub_step) begin
                        tpd_active[2] <= 1'b0;
                        ff_ce_reg[2]  <= 1'b1;
                    end
                end else if (tpd_cnt2 == 26'd0) begin
                    tpd_active[2] <= 1'b0;
                    ff_ce_reg[2]  <= 1'b1;
                end else begin
                    tpd_cnt2 <= tpd_cnt2 - 26'd1;
                end
            end

            // Delayed strobe aligns with updated Q outputs on the next cycle
            ff_ce_d <= ff_ce_bus;
            if (|ff_ce_d) begin
                last_ff_ce <= ff_ce_d;
            end

            // Hardware ripple-hop trace capture
            if (ff0_ce) begin
                trace_start   <= q;
                trace_hops    <= 16'h0000;
                trace_hop_cnt <= 3'd0;
                trace_final   <= q;
            end else if (|ff_ce_d) begin
                trace_final <= q;
                case (trace_hop_cnt)
                    3'd0: begin
                        trace_hops[3:0] <= q;
                        trace_hop_cnt   <= 3'd1;
                    end
                    3'd1: begin
                        trace_hops[7:4] <= q;
                        trace_hop_cnt   <= 3'd2;
                        glitch_pulse    <= 1'b1;
                    end
                    3'd2: begin
                        trace_hops[11:8] <= q;
                        trace_hop_cnt    <= 3'd3;
                        glitch_pulse     <= 1'b1;
                    end
                    3'd3: begin
                        trace_hops[15:12] <= q;
                        trace_hop_cnt     <= 3'd4;
                        glitch_pulse      <= 1'b1;
                    end
                    default: begin
                        trace_hops[15:12] <= q;
                        glitch_pulse      <= 1'b1;
                    end
                endcase
            end
        end
    end
endmodule
