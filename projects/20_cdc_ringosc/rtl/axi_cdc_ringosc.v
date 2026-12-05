`timescale 1ns / 1ps
`include "version.vh"

module axi_cdc_ringosc #(
    parameter integer C_S_AXI_DATA_WIDTH = 32,
    parameter integer C_S_AXI_ADDR_WIDTH = 7,
    parameter integer SIM_MODE           = 0,
    parameter integer STAGES             = 15,
    parameter integer SIM_SKEW_PS        = 0,
    parameter integer SIM_REF_PPM        = 0,
    parameter integer HEAT_FF            = (SIM_MODE != 0) ? 16 : 4096   // FFs je Heizgruppe (4 Gruppen)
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
    input  wire                                S_AXI_RREADY,
    output wire [7:0]                          la
);

    reg  [C_S_AXI_ADDR_WIDTH-1:0] axi_awaddr;
    reg                           axi_awready;
    reg                           axi_wready;
    reg  [1:0]                    axi_bresp;
    reg                           axi_bvalid;
    reg  [C_S_AXI_ADDR_WIDTH-1:0] axi_araddr;
    reg                           axi_arready;
    reg  [C_S_AXI_DATA_WIDTH-1:0] axi_rdata;
    reg  [1:0]                    axi_rresp;
    reg                           axi_rvalid;

    reg         ro_en_r;
    reg         one_ff_r;
    reg  [4:0]  div_k_r;
    reg         rng_en_r;
    reg  [3:0]  rng_exp_r;
    reg         log_lvl_r;
    reg  [15:0] win_ms_r;
    reg         dut_dc_r, ref_burst_r, ref_cont_r;
    reg  [3:0]  meas_exp_r;
    reg  [3:0]  heat_en_r;
    // Periodisches Heizen (ab HW 0x2004): CTRL2[15:12] = heat_per; 0 = dauernd, n > 0 = Rechteck
    // mit Periode 2^(n+20) Takte (100 MHz: n=1 21 ms ... n=12 42,9 s), Start mit "an" beim Schreiben.
    reg  [3:0]  heat_per_r;
    reg         heat_rst_p;
    reg  [35:0] heat_cnt;
    localparam integer PER_SH = (SIM_MODE != 0) ? 3 : 19;   // Simulation: Periode 2^(n+4) Takte
    wire        heat_ph   = (heat_per_r == 4'd0) ? 1'b1 : ~heat_cnt[heat_per_r + PER_SH];
    wire [3:0]  heat_eff  = heat_en_r & {4{heat_ph}};
    wire [7:0]  core_la;
    localparam [15:0] HEAT_FF_W = HEAT_FF;
    wire [31:0] ref_cnt_w, s_dut_w, s_ref_w, s_seq_w, gate_cnt_w;
    wire        meas_now_w, heat_tap_w;
    reg         clear_p;
    reg         win_start_p;
    reg         soft_reset_p;

    reg         evt_pop_p;
    reg         evt_clr_log_p;
    reg  [15:0] event_seq_r;

    wire [31:0] freq_cnt_w, cdc_cnt_w, dis_cnt_w, rng_data_w, rng_cnt_w, rng_raw_w;
    wire        freq_valid_w, win_busy_w, win_done_w, sync_lvl_w;
    wire [15:0] status_word_w;

    wire        evt_wr_en_w;
    wire [31:0] evt_wr_data_w;
    wire [31:0] evt_time_now_w;
    wire [31:0] evt_head_ts_w;
    wire [31:0] evt_head_data_w;
    wire [6:0]  evt_count_w;
    wire        evt_overflow_w;
    wire [15:0] evt_dropped_w;
    wire [31:0] evt_status_w;    // EVT_STATUS aus common/rtl/evt_log.v (overflow Bit 15)

    wire [31:0] usr_access_data_w;
`ifdef USE_USR_ACCESSE2
    wire        usr_access_valid_w;
    USR_ACCESSE2 u_usr_access (
        .CFGCLK(),
        .DATA(usr_access_data_w),
        .DATAVALID(usr_access_valid_w)
    );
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

    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            axi_awaddr  <= {C_S_AXI_ADDR_WIDTH{1'b0}};
            axi_awready <= 1'b0;
            axi_wready  <= 1'b0;
            axi_bresp   <= 2'b00;
            axi_bvalid  <= 1'b0;
        end else begin
            if (!axi_awready && S_AXI_AWVALID && S_AXI_WVALID) begin
                axi_awready <= 1'b1;
                axi_awaddr  <= S_AXI_AWADDR;
            end else begin
                axi_awready <= 1'b0;
            end

            if (!axi_wready && S_AXI_WVALID && S_AXI_AWVALID) begin
                axi_wready <= 1'b1;
            end else begin
                axi_wready <= 1'b0;
            end

            if (slv_reg_wren && !axi_bvalid) begin
                axi_bvalid <= 1'b1;
                axi_bresp  <= 2'b00;
            end else if (S_AXI_BREADY && axi_bvalid) begin
                axi_bvalid <= 1'b0;
            end
        end
    end

    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            ro_en_r <= 1'b0; one_ff_r <= 1'b0; div_k_r <= 5'd10; rng_en_r <= 1'b0;
            rng_exp_r <= 4'd4; log_lvl_r <= 1'b0; win_ms_r <= 16'd1000;
            dut_dc_r <= 1'b0; ref_burst_r <= 1'b0; ref_cont_r <= 1'b0; meas_exp_r <= 4'd0;
            heat_en_r <= 4'd0; heat_per_r <= 4'd0; heat_rst_p <= 1'b0;
            clear_p <= 1'b0; win_start_p <= 1'b0; soft_reset_p <= 1'b0;
            evt_pop_p <= 1'b0; evt_clr_log_p <= 1'b0; event_seq_r <= 16'd0;
        end else begin
            clear_p <= 1'b0; win_start_p <= 1'b0; soft_reset_p <= 1'b0;
            evt_pop_p <= 1'b0; evt_clr_log_p <= 1'b0; heat_rst_p <= 1'b0;

            if (evt_wr_en_w) begin
                event_seq_r <= event_seq_r + 16'd1;
            end

            if (slv_reg_wren) begin
                case (axi_awaddr[6:2])
                    5'h00: begin // 0x00 CTRL
                        if (S_AXI_WSTRB[0]) begin
                            ro_en_r  <= S_AXI_WDATA[0];
                            one_ff_r <= S_AXI_WDATA[1];
                            div_k_r  <= (S_AXI_WDATA[6:2] > 5'd23) ? 5'd23 : S_AXI_WDATA[6:2];
                            clear_p  <= S_AXI_WDATA[7];
                        end
                        if (S_AXI_WSTRB[1]) begin
                            win_start_p  <= S_AXI_WDATA[8];
                            rng_en_r     <= S_AXI_WDATA[9];
                            rng_exp_r    <= S_AXI_WDATA[13:10];
                            soft_reset_p <= S_AXI_WDATA[14];
                            log_lvl_r    <= S_AXI_WDATA[15];
                        end
                    end
                    5'h01: begin // 0x04 WIN
                        if (S_AXI_WSTRB[0]) win_ms_r[7:0]  <= S_AXI_WDATA[7:0];
                        if (S_AXI_WSTRB[1]) win_ms_r[15:8] <= S_AXI_WDATA[15:8];
                    end
                    5'h0B: begin // 0x2C EVT_CTRL
                        if (S_AXI_WSTRB[0]) begin
                            evt_pop_p     <= S_AXI_WDATA[0];
                            evt_clr_log_p <= S_AXI_WDATA[1];
                        end
                    end
                    5'h10: begin // 0x40 CTRL2 (BTI-Test)
                        if (S_AXI_WSTRB[0]) begin
                            dut_dc_r    <= S_AXI_WDATA[0];
                            ref_burst_r <= S_AXI_WDATA[1];
                            ref_cont_r  <= S_AXI_WDATA[2];
                            meas_exp_r  <= S_AXI_WDATA[7:4];
                        end
                        if (S_AXI_WSTRB[1]) begin
                            heat_en_r  <= S_AXI_WDATA[11:8];
                            heat_per_r <= S_AXI_WDATA[15:12];
                            heat_rst_p <= 1'b1;          // Phase neu starten: zuerst "an"
                        end
                    end
                    default: ;
                endcase
            end
        end
    end

    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            axi_araddr  <= {C_S_AXI_ADDR_WIDTH{1'b0}};
            axi_arready <= 1'b0;
            axi_rdata   <= {C_S_AXI_DATA_WIDTH{1'b0}};
            axi_rresp   <= 2'b00;
            axi_rvalid  <= 1'b0;
        end else begin
            if (!axi_arready && S_AXI_ARVALID) begin
                axi_arready <= 1'b1;
                axi_araddr  <= S_AXI_ARADDR;
            end else begin
                axi_arready <= 1'b0;
            end

            if (slv_reg_rden) begin
                axi_rvalid <= 1'b1;
                axi_rresp  <= 2'b00;
                case (axi_araddr[6:2])
                    5'h00: axi_rdata <= {16'd0, log_lvl_r, 1'b0, rng_exp_r, rng_en_r, 1'b0, 1'b0, div_k_r, one_ff_r, ro_en_r};
                    5'h01: axi_rdata <= {16'd0, win_ms_r};
                    5'h02: axi_rdata <= {event_seq_r, status_word_w};
                    5'h03: axi_rdata <= freq_cnt_w;
                    5'h04: axi_rdata <= cdc_cnt_w;
                    5'h05: axi_rdata <= dis_cnt_w;
                    5'h06: axi_rdata <= `CDC_RINGOSC_HW_VERSION;
                    5'h07: axi_rdata <= usr_access_data_w;
                    5'h08: axi_rdata <= evt_status_w;
                    5'h09: axi_rdata <= evt_head_ts_w;
                    5'h0A: axi_rdata <= evt_head_data_w;
                    5'h0B: axi_rdata <= 32'd0;
                    5'h0C: axi_rdata <= evt_time_now_w;
                    5'h0D: axi_rdata <= rng_data_w;
                    5'h0E: axi_rdata <= rng_cnt_w;
                    5'h0F: axi_rdata <= rng_raw_w;
                    5'h10: axi_rdata <= {16'd0, heat_per_r, heat_en_r, meas_exp_r, 1'b0, ref_cont_r, ref_burst_r, dut_dc_r};
                    5'h11: axi_rdata <= ref_cnt_w;
                    5'h12: axi_rdata <= s_dut_w;
                    5'h13: axi_rdata <= s_ref_w;
                    5'h14: axi_rdata <= s_seq_w;
                    5'h15: axi_rdata <= gate_cnt_w;
                    5'h16: axi_rdata <= {heat_tap_w, meas_now_w, heat_ph, 9'd0, 4'd4, HEAT_FF_W};
                    default: axi_rdata <= 32'd0;
                endcase
            end else if (S_AXI_RREADY && axi_rvalid) begin
                axi_rvalid <= 1'b0;
            end
        end
    end

    cdc_ringosc_core #(.SIM_MODE(SIM_MODE), .STAGES(STAGES), .SIM_SKEW_PS(SIM_SKEW_PS), .SIM_REF_PPM(SIM_REF_PPM)) u_core (
        .clk(S_AXI_ACLK),
        .rst_n(S_AXI_ARESETN && !soft_reset_p),
        .ro_en(ro_en_r),
        .one_ff(one_ff_r),
        .div_k(div_k_r),
        .clear(clear_p),
        .win_start(win_start_p),
        .win_ms(win_ms_r),
        .rng_en(rng_en_r),
        .rng_exp(rng_exp_r),
        .log_lvl(log_lvl_r),
        .dut_dc(dut_dc_r),
        .ref_burst(ref_burst_r),
        .ref_cont(ref_cont_r),
        .meas_exp(meas_exp_r),
        .heat_on(|heat_en_r),
        .ref_cnt(ref_cnt_w),
        .s_dut(s_dut_w),
        .s_ref(s_ref_w),
        .s_seq(s_seq_w),
        .gate_cnt(gate_cnt_w),
        .meas_now(meas_now_w),
        .freq_cnt(freq_cnt_w),
        .freq_valid(freq_valid_w),
        .cdc_cnt(cdc_cnt_w),
        .dis_cnt(dis_cnt_w),
        .win_busy(win_busy_w),
        .win_done(win_done_w),
        .sync_lvl(sync_lvl_w),
        .rng_data(rng_data_w),
        .rng_cnt(rng_cnt_w),
        .rng_raw(rng_raw_w),
        .la(core_la),
        .status_word(status_word_w)
    );

    // Phasenzaehler fuer periodisches Heizen; Status/Event-Log zeigen die Konfiguration (|heat_en_r),
    // J13-6 (la[6]) die tatsaechliche Heizphase als Lock-in-Referenz.
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN || heat_rst_p) heat_cnt <= 36'd0;
        else                              heat_cnt <= heat_cnt + 36'd1;
    end
    assign la = {core_la[7], |heat_eff, core_la[5:0]};

    heater #(.GROUPS(4), .FF_PER_GROUP(HEAT_FF)) u_heat (
        .clk(S_AXI_ACLK),
        .en(heat_eff),
        .tap(heat_tap_w)
    );

    evt_detect u_evt_detect (
        .clk(S_AXI_ACLK),
        .rst_n(S_AXI_ARESETN),
        .arm_in(S_AXI_ARESETN && !soft_reset_p),
        .status_16(status_word_w),
        .event_seq(event_seq_r),
        .wr_en(evt_wr_en_w),
        .wr_data(evt_wr_data_w)
    );

    evt_log #(
        .TS_W(32),
        .DATA_W(32),
        .DEPTH(64),
        .DROP_W(16),
        .ASYNC_RST(0)
    ) u_evt_log (
        .clk(S_AXI_ACLK),
        .rst_n(S_AXI_ARESETN && !soft_reset_p),
        .wr_en(evt_wr_en_w),
        .wr_data(evt_wr_data_w),
        .pop_en(evt_pop_p),
        .clr_log(evt_clr_log_p),
        .time_now(evt_time_now_w),
        .head_ts(evt_head_ts_w),
        .head_data(evt_head_data_w),
        .count(evt_count_w),
        .overflow(evt_overflow_w),
        .dropped_cnt(evt_dropped_w),
        .status_word(evt_status_w)
    );

endmodule
