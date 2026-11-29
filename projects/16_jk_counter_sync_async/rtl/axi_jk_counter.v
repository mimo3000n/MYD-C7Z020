`timescale 1ns / 1ps

module axi_jk_counter #(
    parameter integer C_S_AXI_DATA_WIDTH = 32,
    parameter integer C_S_AXI_ADDR_WIDTH = 6,
    parameter integer SIM_MODE           = 0
) (
    input  wire                          s_axi_aclk,
    input  wire                          s_axi_aresetn,

    input  wire [C_S_AXI_ADDR_WIDTH-1:0] s_axi_awaddr,
    input  wire [2:0]                    s_axi_awprot,
    input  wire                          s_axi_awvalid,
    output reg                           s_axi_awready,

    input  wire [C_S_AXI_DATA_WIDTH-1:0] s_axi_wdata,
    input  wire [3:0]                    s_axi_wstrb,
    input  wire                          s_axi_wvalid,
    output reg                           s_axi_wready,

    output reg  [1:0]                    s_axi_bresp,
    output reg                           s_axi_bvalid,
    input  wire                          s_axi_bready,

    input  wire [C_S_AXI_ADDR_WIDTH-1:0] s_axi_araddr,
    input  wire [2:0]                    s_axi_arprot,
    input  wire                          s_axi_arvalid,
    output reg                           s_axi_arready,

    output reg  [C_S_AXI_DATA_WIDTH-1:0] s_axi_rdata,
    output reg  [1:0]                    s_axi_rresp,
    output reg                           s_axi_rvalid,
    input  wire                          s_axi_rready
);
    localparam [31:0] VERSION_ID = 32'h1601_0001;
    localparam [23:0] STEP_VIS_CYCLES = (SIM_MODE != 0) ? 24'd4 : 24'd8_000_000;

    // AXI4-Lite internal handshake
    reg                          aw_en;
    reg [C_S_AXI_ADDR_WIDTH-1:0] axi_awaddr;
    reg [C_S_AXI_ADDR_WIDTH-1:0] axi_araddr;
    wire                         slv_reg_wren;
    wire                         slv_reg_rden;

    // Control registers
    reg       reg_enable;
    reg [1:0] reg_speed_sel;
    reg [1:0] reg_mode_sel;   // 0=SYNC, 1=ASYNC, 2=COMPARE
    reg       reg_dir;        // 0=UP, 1=DOWN
    reg [2:0] reg_tpd_sel;    // default 4 (150 ms)
    reg       reg_manual_clk;
    reg       manual_clk_d;
    reg [3:0] reg_load_val;

    // W1P strobes
    reg pulse_step;
    reg pulse_soft_reset;
    reg pulse_clear_cnt;
    reg pulse_sub_step;
    reg pulse_load;
    reg pulse_preset_all;
    reg pulse_clear_all;

    // Clock divider & pulse stretcher
    reg [27:0] div_cnt;
    reg [27:0] div_period;
    reg        auto_ce;
    reg [23:0] step_vis_cnt;

    // Telemetry counters
    reg [31:0] clk_cnt;
    reg [31:0] glitch_cnt;
    reg [31:0] overrun_cnt;
    reg        overrun_flag;
    reg [11:0] event_seq;

    // Counter outputs
    wire [3:0]  q_sync, q_sync_n, sync_jk, sync_next;
    wire        sync_rco;
    wire [3:0]  q_async, q_async_n, last_ff_ce;
    wire        ripple_busy;
    wire [2:0]  tpd_pending;
    wire        async_hop_pulse;
    wire        glitch_pulse;
    wire        overrun_pulse;
    wire [15:0] trace_hops;
    wire [2:0]  trace_hop_cnt;
    wire [3:0]  trace_start;
    wire [3:0]  trace_final;
    wire        trace_had_glitch;

    wire manual_rise = reg_manual_clk & ~manual_clk_d;
    wire master_ce   = auto_ce | pulse_step | manual_rise;

    wire sync_active  = (reg_mode_sel != 2'd1);
    wire async_active = (reg_mode_sel != 2'd0);
    wire sync_ce      = master_ce & sync_active;
    wire async_ce     = master_ce & async_active;

    wire       core_rst_n = s_axi_aresetn & ~pulse_soft_reset;
    wire [3:0] q_out      = (reg_mode_sel == 2'd1) ? q_async : q_sync;
    wire       mismatch   = (q_sync != q_async);
    wire       clk_vis    = (reg_enable & (div_cnt < (div_period >> 1))) |
                            reg_manual_clk | (step_vis_cnt != 24'd0);

    always @(*) begin
        if (SIM_MODE != 0) begin
            case (reg_speed_sel)
                2'd0:    div_period = 28'd64;
                2'd1:    div_period = 28'd32;
                2'd2:    div_period = 28'd16;
                default: div_period = 28'd8;
            endcase
        end else begin
            case (reg_speed_sel)
                2'd0:    div_period = 28'd200_000_000;
                2'd1:    div_period = 28'd100_000_000;
                2'd2:    div_period = 28'd50_000_000;
                default: div_period = 28'd20_000_000;
            endcase
        end
    end

    jk_counter_sync u_sync (
        .clk        (s_axi_aclk),
        .rst_n      (core_rst_n),
        .clk_ce     (sync_ce),
        .dir        (reg_dir),
        .load_en    (pulse_load),
        .load_val   (reg_load_val),
        .preset_all (pulse_preset_all),
        .clear_all  (pulse_clear_all),
        .q          (q_sync),
        .q_n        (q_sync_n),
        .jk_in      (sync_jk),
        .q_next     (sync_next),
        .rco        (sync_rco)
    );

    jk_counter_async #(
        .SIM_MODE (SIM_MODE)
    ) u_async (
        .clk              (s_axi_aclk),
        .rst_n            (core_rst_n),
        .clk_ce           (async_ce),
        .dir              (reg_dir),
        .tpd_sel          (reg_tpd_sel),
        .sub_step         (pulse_sub_step),
        .load_en          (pulse_load),
        .load_val         (reg_load_val),
        .preset_all       (pulse_preset_all),
        .clear_all        (pulse_clear_all),
        .q                (q_async),
        .q_n              (q_async_n),
        .ripple_busy      (ripple_busy),
        .tpd_pending      (tpd_pending),
        .last_ff_ce       (last_ff_ce),
        .hop_pulse        (async_hop_pulse),
        .glitch_pulse     (glitch_pulse),
        .overrun_pulse    (overrun_pulse),
        .trace_hops       (trace_hops),
        .trace_hop_cnt    (trace_hop_cnt),
        .trace_start      (trace_start),
        .trace_final      (trace_final),
        .trace_had_glitch (trace_had_glitch)
    );

    // --- AXI4-Lite Write Address & Data Handshake ---
    always @(posedge s_axi_aclk) begin
        if (!s_axi_aresetn) begin
            s_axi_awready <= 1'b0;
            s_axi_wready  <= 1'b0;
            aw_en         <= 1'b1;
            axi_awaddr    <= {C_S_AXI_ADDR_WIDTH{1'b0}};
        end else begin
            if (~s_axi_awready && s_axi_awvalid && s_axi_wvalid && aw_en) begin
                s_axi_awready <= 1'b1;
                s_axi_wready  <= 1'b1;
                aw_en         <= 1'b0;
                axi_awaddr    <= s_axi_awaddr;
            end else begin
                s_axi_awready <= 1'b0;
                s_axi_wready  <= 1'b0;
                if (s_axi_bready && s_axi_bvalid) begin
                    aw_en <= 1'b1;
                end
            end
        end
    end

    assign slv_reg_wren = s_axi_awready & s_axi_awvalid & s_axi_wready & s_axi_wvalid;

    always @(posedge s_axi_aclk) begin
        if (!s_axi_aresetn) begin
            s_axi_bvalid <= 1'b0;
            s_axi_bresp  <= 2'b00;
        end else if (slv_reg_wren && ~s_axi_bvalid) begin
            s_axi_bvalid <= 1'b1;
            s_axi_bresp  <= 2'b00;
        end else if (s_axi_bvalid && s_axi_bready) begin
            s_axi_bvalid <= 1'b0;
        end
    end

    // --- Register Writes & W1P Strobe Generation ---
    always @(posedge s_axi_aclk) begin
        if (!s_axi_aresetn) begin
            reg_enable       <= 1'b0;
            reg_speed_sel    <= 2'd1;
            reg_mode_sel     <= 2'd2; // COMPARE default
            reg_dir          <= 1'b0; // UP default
            reg_tpd_sel      <= 3'd4; // 150 ms default
            reg_manual_clk   <= 1'b0;
            manual_clk_d     <= 1'b0;
            reg_load_val     <= 4'h7; // 0111 default for quick worst-case demo
            pulse_step       <= 1'b0;
            pulse_soft_reset <= 1'b0;
            pulse_clear_cnt  <= 1'b0;
            pulse_sub_step   <= 1'b0;
            pulse_load       <= 1'b0;
            pulse_preset_all <= 1'b0;
            pulse_clear_all  <= 1'b0;
        end else begin
            manual_clk_d     <= reg_manual_clk;
            pulse_step       <= 1'b0;
            pulse_soft_reset <= 1'b0;
            pulse_clear_cnt  <= 1'b0;
            pulse_sub_step   <= 1'b0;
            pulse_load       <= 1'b0;
            pulse_preset_all <= 1'b0;
            pulse_clear_all  <= 1'b0;

            if (slv_reg_wren) begin
                case (axi_awaddr[5:2])
                    4'h0: begin
                        if (s_axi_wstrb[0]) begin
                            reg_enable       <= s_axi_wdata[0];
                            reg_speed_sel    <= s_axi_wdata[2:1];
                            pulse_step       <= s_axi_wdata[3];
                            pulse_soft_reset <= s_axi_wdata[4];
                            pulse_clear_cnt  <= s_axi_wdata[5];
                            reg_mode_sel     <= (s_axi_wdata[7:6] == 2'd3) ? 2'd2 : s_axi_wdata[7:6];
                        end
                        if (s_axi_wstrb[1]) begin
                            reg_dir        <= s_axi_wdata[8];
                            reg_tpd_sel    <= s_axi_wdata[11:9];
                            pulse_sub_step <= s_axi_wdata[12];
                            reg_manual_clk <= s_axi_wdata[13];
                        end
                    end
                    4'h1: begin
                        if (s_axi_wstrb[0]) begin
                            reg_load_val     <= s_axi_wdata[3:0];
                            pulse_load       <= s_axi_wdata[4];
                            pulse_preset_all <= s_axi_wdata[5];
                            pulse_clear_all  <= s_axi_wdata[6];
                        end
                    end
                    default: ;
                endcase
            end
        end
    end

    // --- Clock Divider, Visual Pulse Stretcher & Telemetry Counters ---
    always @(posedge s_axi_aclk) begin
        if (!s_axi_aresetn) begin
            div_cnt      <= 28'd0;
            auto_ce      <= 1'b0;
            step_vis_cnt <= 24'd0;
            clk_cnt      <= 32'd0;
            glitch_cnt   <= 32'd0;
            overrun_cnt  <= 32'd0;
            overrun_flag <= 1'b0;
            event_seq    <= 12'd0;
        end else begin
            auto_ce <= 1'b0;

            if (pulse_soft_reset || !reg_enable) begin
                div_cnt <= 28'd0;
            end else if (div_cnt >= div_period - 28'd1) begin
                div_cnt <= 28'd0;
                auto_ce <= 1'b1;
            end else begin
                div_cnt <= div_cnt + 28'd1;
            end

            if (pulse_soft_reset) begin
                step_vis_cnt <= 24'd0;
            end else if (pulse_step) begin
                step_vis_cnt <= STEP_VIS_CYCLES;
            end else if (step_vis_cnt != 24'd0) begin
                step_vis_cnt <= step_vis_cnt - 24'd1;
            end

            if (pulse_soft_reset || pulse_clear_cnt) begin
                clk_cnt      <= 32'd0;
                glitch_cnt   <= 32'd0;
                overrun_cnt  <= 32'd0;
                overrun_flag <= 1'b0;
            end else begin
                if (master_ce) begin
                    clk_cnt <= clk_cnt + 32'd1;
                end
                if (glitch_pulse) begin
                    glitch_cnt <= glitch_cnt + 32'd1;
                end
                if (overrun_pulse) begin
                    overrun_cnt  <= overrun_cnt + 32'd1;
                    overrun_flag <= 1'b1;
                end
            end

            if (pulse_soft_reset || pulse_load || pulse_preset_all || pulse_clear_all ||
                master_ce || async_hop_pulse) begin
                event_seq <= event_seq + 12'd1;
            end
        end
    end

    // --- AXI4-Lite Read Channel ---
    always @(posedge s_axi_aclk) begin
        if (!s_axi_aresetn) begin
            s_axi_arready <= 1'b0;
            axi_araddr    <= {C_S_AXI_ADDR_WIDTH{1'b0}};
        end else if (~s_axi_arready && s_axi_arvalid) begin
            s_axi_arready <= 1'b1;
            axi_araddr    <= s_axi_araddr;
        end else begin
            s_axi_arready <= 1'b0;
        end
    end

    assign slv_reg_rden = s_axi_arready & s_axi_arvalid & ~s_axi_rvalid;

    always @(posedge s_axi_aclk) begin
        if (!s_axi_aresetn) begin
            s_axi_rvalid <= 1'b0;
            s_axi_rresp  <= 2'b00;
            s_axi_rdata  <= 32'd0;
        end else if (slv_reg_rden) begin
            s_axi_rvalid <= 1'b1;
            s_axi_rresp  <= 2'b00;
            case (axi_araddr[5:2])
                4'h0: s_axi_rdata <= {
                    18'd0, reg_manual_clk, 1'b0, reg_tpd_sel, reg_dir,
                    reg_mode_sel, 3'b000, reg_speed_sel, reg_enable
                };
                4'h1: s_axi_rdata <= {28'd0, reg_load_val};
                4'h2: s_axi_rdata <= {
                    event_seq, sync_rco, tpd_pending, overrun_flag,
                    mismatch, ripple_busy, clk_vis, q_out, q_async, q_sync
                };
                4'h3: s_axi_rdata <= {
                    12'd0, sync_next, last_ff_ce, q_async_n, q_sync_n, sync_jk
                };
                4'h4: s_axi_rdata <= {
                    4'd0, trace_had_glitch, trace_final, trace_start,
                    trace_hop_cnt, trace_hops
                };
                4'h5: s_axi_rdata <= clk_cnt;
                4'h6: s_axi_rdata <= glitch_cnt;
                4'h7: s_axi_rdata <= overrun_cnt;
                4'h8: s_axi_rdata <= {4'd0, div_cnt};
                4'h9: s_axi_rdata <= VERSION_ID;
                default: s_axi_rdata <= 32'd0;
            endcase
        end else if (s_axi_rvalid && s_axi_rready) begin
            s_axi_rvalid <= 1'b0;
        end
    end
endmodule
