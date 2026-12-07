`timescale 1ns / 1ps
`include "version.vh"
// axi_ttl_7474.v - AXI4-Lite-Slave (0x43C00000) fuer ttl_7474_core
// 0x00 CTRL   R/W [1:0] policy [2] chain [3] jit_en [5:4] jit_p [6] gate_run
//                 ab 0x1902: [7] gate_inert, [15:12] gate_dly (Gatterlaufzeit, 0 = 1)
//             W1P [8] soft_reset [9] clear_cnt [10] step_clk [11] gate_step
// 0x04 PINS   R/W [7:0] D1 CP1 PRE1_n CLR1_n D2 CP2 PRE2_n CLR2_n, [11:8] setup, [15:12] hold
// 0x08 STATUS R   [15:0] Statuswort, [31:16] event_seq
// 0x0C GATES  R   [5:0] G1..G6 FF1, [13:8] FF2, [16]/[17] Ruhe FF1/FF2,
//                 [27:24] wirksam D1 CP1 D2 CP2, [31] osc_flag
// 0x10 VIOL_CNT, 0x14 MISM_CNT, 0x18 VERSION, 0x1C BUILD_TS, 0x20..0x30 Event-Log
// 0x34 STIM   R/W [7:0] offset, [8] D-Ziel, W1P [9] arm
// 0x38 STIM_RES R [0] done [1] busy [2] su [3] ho [4] Q Verhalten [5] Q Gatter
//                 [6] Gatter schwingt [15:8] offset [31:16] unruhige Schritte
// 0x3C SETTLE R   [15:0] letzte, [31:16] laengste Unruhe FF1 (Schritte)
// 0x40 GDLY   R/W ab 0x1903: [31] Laufzeit je Gatter an, je Gatter k (G1..G6): [4k+1:4k] steigend-1,
//                 [4k+3:4k+2] fallend-1 (1 ... 4 Schritte), gilt fuer FF1 und FF2
// 0x44 PROF_TG R  ab 0x1904: Wechsel je Gatter FF1 im letzten Stimulus, 6 x 5 Bit (G1 in [4:0])
// 0x48 PROF_T  R  [8:0] Zeit des letzten Wechsels G1..G4, [24:16] G5/G6 (Takte ab Messbeginn)
// 0x4C PROF_LO R  [15:0] unruhige Schritte mit G2 = 0
module axi_ttl_7474 #(
    parameter integer C_S_AXI_DATA_WIDTH = 32,
    parameter integer C_S_AXI_ADDR_WIDTH = 7,
    parameter integer SIM_MODE           = 0
) (
    input  wire                                S_AXI_ACLK,
    input  wire                                S_AXI_ARESETN,
    input  wire [C_S_AXI_ADDR_WIDTH-1:0]       S_AXI_AWADDR,
    input  wire [2:0]                          S_AXI_AWPROT,
    input  wire                                S_AXI_AWVALID,
    output wire                                S_AXI_AWREADY,
    input  wire [C_S_AXI_DATA_WIDTH-1:0]       S_AXI_WDATA,
    input  wire [(C_S_AXI_DATA_WIDTH/8)-1:0]   S_AXI_WSTRB,
    input  wire                                S_AXI_WVALID,
    output wire                                S_AXI_WREADY,
    output wire [1:0]                          S_AXI_BRESP,
    output wire                                S_AXI_BVALID,
    input  wire                                S_AXI_BREADY,
    input  wire [C_S_AXI_ADDR_WIDTH-1:0]       S_AXI_ARADDR,
    input  wire [2:0]                          S_AXI_ARPROT,
    input  wire                                S_AXI_ARVALID,
    output wire                                S_AXI_ARREADY,
    output wire [C_S_AXI_DATA_WIDTH-1:0]       S_AXI_RDATA,
    output wire [1:0]                          S_AXI_RRESP,
    output wire                                S_AXI_RVALID,
    input  wire                                S_AXI_RREADY
);
    reg  [C_S_AXI_ADDR_WIDTH-1:0] axi_awaddr, axi_araddr;
    reg         axi_awready, axi_wready, axi_bvalid, axi_arready, axi_rvalid;
    reg  [1:0]  axi_bresp, axi_rresp;
    reg  [C_S_AXI_DATA_WIDTH-1:0] axi_rdata;

    reg  [7:0]  ctrl_r;              // [1:0] policy [2] chain [3] jit_en [5:4] jit_p [6] gate_run [7] gate_inert
    reg  [3:0]  gate_dly_r;
    reg         gd_en_r;
    reg  [23:0] gd_r;
    reg  [7:0]  pins_r;
    reg  [3:0]  setup_win_r, hold_win_r;
    reg  [7:0]  stim_offset_r;
    reg         stim_d_r;
    reg         soft_reset_p, clear_cnt_p, step_clk_p, gate_step_p, stim_arm_p;
    reg         evt_pop_p, evt_clr_log_p;
    reg  [15:0] event_seq_r;

    wire [5:0]  g1_w, g2_w;
    wire [3:0]  pins_eff_w;
    wire        stable1_w, stable2_w, q1b_w, q2b_w, viol_flag_w, mism_flag_w, osc_flag_w;
    wire [31:0] viol_cnt_w, mism_cnt_w;
    wire [15:0] settle_last_w, settle_max_w, status_word_w, stim_settle_w;
    wire [29:0] prof_tg_w;
    wire [8:0]  prof_t_in_w, prof_t_out_w;
    wire [15:0] prof_g2lo_w;
    wire        stim_busy_w, stim_done_w, stim_su_w, stim_ho_w, stim_qb_w, stim_qg_w, stim_osc_w;

    wire        evt_wr_en_w;
    wire [31:0] evt_wr_data_w, evt_time_now_w, evt_head_ts_w, evt_head_data_w, evt_status_w;
    wire [6:0]  evt_count_w;
    wire        evt_overflow_w;
    wire [15:0] evt_dropped_w;

    wire [31:0] usr_access_data_w;
`ifdef USE_USR_ACCESSE2
    wire        usr_access_valid_w;
    USR_ACCESSE2 u_usr_access (.CFGCLK(), .DATA(usr_access_data_w), .DATAVALID(usr_access_valid_w));
`else
    assign usr_access_data_w = 32'd0;
`endif

    assign S_AXI_AWREADY = axi_awready;
    assign S_AXI_WREADY  = axi_wready;
    assign S_AXI_BRESP   = axi_bresp;
    assign S_AXI_BVALID  = axi_bvalid;
    assign S_AXI_ARREADY = axi_arready;
    assign S_AXI_RDATA   = axi_rdata;
    assign S_AXI_RRESP   = axi_rresp;
    assign S_AXI_RVALID  = axi_rvalid;

    wire slv_reg_wren = axi_wready && S_AXI_WVALID && axi_awready && S_AXI_AWVALID;
    wire slv_reg_rden = axi_arready && S_AXI_ARVALID && !axi_rvalid;

    // Schreibkanal (wie 18)
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            axi_awaddr <= {C_S_AXI_ADDR_WIDTH{1'b0}}; axi_awready <= 1'b0;
            axi_wready <= 1'b0; axi_bresp <= 2'b00; axi_bvalid <= 1'b0;
        end else begin
            if (!axi_awready && S_AXI_AWVALID && S_AXI_WVALID) begin
                axi_awready <= 1'b1; axi_awaddr <= S_AXI_AWADDR;
            end else axi_awready <= 1'b0;
            axi_wready <= (!axi_wready && S_AXI_WVALID && S_AXI_AWVALID);
            if (slv_reg_wren && !axi_bvalid) begin
                axi_bvalid <= 1'b1; axi_bresp <= 2'b00;
            end else if (S_AXI_BREADY && axi_bvalid) axi_bvalid <= 1'b0;
        end
    end

    // Register und W1P-Impulse
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            ctrl_r <= 8'h40; gate_dly_r <= 4'd0; gd_en_r <= 1'b0; gd_r <= 24'd0; pins_r <= 8'hCC; setup_win_r <= 4'd0; hold_win_r <= 4'd0;
            stim_offset_r <= 8'd0; stim_d_r <= 1'b0; event_seq_r <= 16'd0;
            soft_reset_p <= 1'b0; clear_cnt_p <= 1'b0; step_clk_p <= 1'b0;
            gate_step_p <= 1'b0; stim_arm_p <= 1'b0; evt_pop_p <= 1'b0; evt_clr_log_p <= 1'b0;
        end else begin
            soft_reset_p <= 1'b0; clear_cnt_p <= 1'b0; step_clk_p <= 1'b0;
            gate_step_p <= 1'b0; stim_arm_p <= 1'b0; evt_pop_p <= 1'b0; evt_clr_log_p <= 1'b0;
            if (evt_wr_en_w) event_seq_r <= event_seq_r + 16'd1;
            if (slv_reg_wren) begin
                case (axi_awaddr[6:2])
                    5'h00: begin
                        if (S_AXI_WSTRB[0]) ctrl_r <= S_AXI_WDATA[7:0];
                        if (S_AXI_WSTRB[1]) begin
                            gate_dly_r   <= S_AXI_WDATA[15:12];
                            soft_reset_p <= S_AXI_WDATA[8];  clear_cnt_p <= S_AXI_WDATA[9];
                            step_clk_p   <= S_AXI_WDATA[10]; gate_step_p <= S_AXI_WDATA[11];
                        end
                    end
                    5'h01: begin
                        if (S_AXI_WSTRB[0]) pins_r <= S_AXI_WDATA[7:0];
                        if (S_AXI_WSTRB[1]) begin
                            setup_win_r <= S_AXI_WDATA[11:8]; hold_win_r <= S_AXI_WDATA[15:12];
                        end
                    end
                    5'h0B: if (S_AXI_WSTRB[0]) begin
                        evt_pop_p <= S_AXI_WDATA[0]; evt_clr_log_p <= S_AXI_WDATA[1];
                    end
                    5'h0D: begin
                        if (S_AXI_WSTRB[0]) stim_offset_r <= S_AXI_WDATA[7:0];
                        if (S_AXI_WSTRB[1]) begin
                            stim_d_r <= S_AXI_WDATA[8]; stim_arm_p <= S_AXI_WDATA[9];
                        end
                    end
                    5'h10: begin
                        if (S_AXI_WSTRB[0]) gd_r[7:0]   <= S_AXI_WDATA[7:0];
                        if (S_AXI_WSTRB[1]) gd_r[15:8]  <= S_AXI_WDATA[15:8];
                        if (S_AXI_WSTRB[2]) gd_r[23:16] <= S_AXI_WDATA[23:16];
                        if (S_AXI_WSTRB[3]) gd_en_r     <= S_AXI_WDATA[31];
                    end
                    default: ;
                endcase
            end
        end
    end

    // Lesekanal
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            axi_araddr <= {C_S_AXI_ADDR_WIDTH{1'b0}}; axi_arready <= 1'b0;
            axi_rdata <= {C_S_AXI_DATA_WIDTH{1'b0}}; axi_rresp <= 2'b00; axi_rvalid <= 1'b0;
        end else begin
            if (!axi_arready && S_AXI_ARVALID) begin
                axi_arready <= 1'b1; axi_araddr <= S_AXI_ARADDR;
            end else axi_arready <= 1'b0;
            if (slv_reg_rden) begin
                axi_rvalid <= 1'b1; axi_rresp <= 2'b00;
                case (axi_araddr[6:2])
                    5'h00: axi_rdata <= {16'd0, gate_dly_r, 4'd0, ctrl_r};
                    5'h01: axi_rdata <= {16'd0, hold_win_r, setup_win_r, pins_r};
                    5'h02: axi_rdata <= {event_seq_r, status_word_w};
                    5'h03: axi_rdata <= {osc_flag_w, 3'd0, pins_eff_w, 6'd0, stable2_w, stable1_w,
                                        2'd0, g2_w, 2'd0, g1_w};
                    5'h04: axi_rdata <= viol_cnt_w;
                    5'h05: axi_rdata <= mism_cnt_w;
                    5'h06: axi_rdata <= `TTL_7474_HW_VERSION;
                    5'h07: axi_rdata <= usr_access_data_w;
                    5'h08: axi_rdata <= evt_status_w;
                    5'h09: axi_rdata <= evt_head_ts_w;
                    5'h0A: axi_rdata <= evt_head_data_w;
                    5'h0B: axi_rdata <= 32'd0;
                    5'h0C: axi_rdata <= evt_time_now_w;
                    5'h0D: axi_rdata <= {23'd0, stim_d_r, stim_offset_r};
                    5'h0E: axi_rdata <= {stim_settle_w, stim_offset_r, 1'b0, stim_osc_w, stim_qg_w,
                                        stim_qb_w, stim_ho_w, stim_su_w, stim_busy_w, stim_done_w};
                    5'h0F: axi_rdata <= {settle_max_w, settle_last_w};
                    5'h10: axi_rdata <= {gd_en_r, 7'd0, gd_r};
                    5'h11: axi_rdata <= {2'd0, prof_tg_w};
                    5'h12: axi_rdata <= {7'd0, prof_t_out_w, 7'd0, prof_t_in_w};
                    5'h13: axi_rdata <= {16'd0, prof_g2lo_w};
                    default: axi_rdata <= 32'd0;
                endcase
            end else if (S_AXI_RREADY && axi_rvalid) axi_rvalid <= 1'b0;
        end
    end

    ttl_7474_core #(.SIM_MODE(SIM_MODE)) u_core (
        .clk(S_AXI_ACLK), .rst_n(S_AXI_ARESETN), .soft_reset(soft_reset_p),
        .clear_cnt(clear_cnt_p), .pins_in(pins_r), .chain(ctrl_r[2]),
        .viol_policy(ctrl_r[1:0]), .setup_win(setup_win_r), .hold_win(hold_win_r),
        .jit_en(ctrl_r[3]), .jit_p(ctrl_r[5:4]), .gate_run(ctrl_r[6]),
        .gate_dly(gate_dly_r), .gate_inert(ctrl_r[7]), .gate_gd_en(gd_en_r), .gate_gd(gd_r),
        .gate_step(gate_step_p), .step_clk(step_clk_p), .stim_arm(stim_arm_p),
        .stim_offset(stim_offset_r), .stim_d(stim_d_r),
        .g1(g1_w), .g2(g2_w), .stable1(stable1_w), .stable2(stable2_w), .pins_eff(pins_eff_w),
        .q1b(q1b_w), .q2b(q2b_w), .viol_flag(viol_flag_w), .mism_flag(mism_flag_w),
        .osc_flag(osc_flag_w), .viol_cnt(viol_cnt_w), .mism_cnt(mism_cnt_w),
        .settle_last(settle_last_w), .settle_max(settle_max_w), .status_word(status_word_w),
        .stim_busy(stim_busy_w), .stim_done(stim_done_w), .stim_su(stim_su_w),
        .stim_ho(stim_ho_w), .stim_qb(stim_qb_w), .stim_qg(stim_qg_w), .stim_osc(stim_osc_w),
        .stim_settle(stim_settle_w),
        .prof_tg(prof_tg_w), .prof_t_in(prof_t_in_w), .prof_t_out(prof_t_out_w), .prof_g2lo(prof_g2lo_w)
    );

    evt_detect u_evt_detect (
        .clk(S_AXI_ACLK), .rst_n(S_AXI_ARESETN), .arm_in(S_AXI_ARESETN && !soft_reset_p),
        .status_16(status_word_w), .event_seq(event_seq_r),
        .wr_en(evt_wr_en_w), .wr_data(evt_wr_data_w)
    );

    evt_log #(.TS_W(32), .DATA_W(32), .DEPTH(64), .DROP_W(16), .ASYNC_RST(0)) u_evt_log (
        .clk(S_AXI_ACLK), .rst_n(S_AXI_ARESETN && !soft_reset_p),
        .wr_en(evt_wr_en_w), .wr_data(evt_wr_data_w), .pop_en(evt_pop_p),
        .clr_log(evt_clr_log_p), .time_now(evt_time_now_w), .head_ts(evt_head_ts_w),
        .head_data(evt_head_data_w), .count(evt_count_w), .overflow(evt_overflow_w),
        .dropped_cnt(evt_dropped_w), .status_word(evt_status_w)
    );
endmodule
