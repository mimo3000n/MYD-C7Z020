`timescale 1ns / 1ps
`include "version.vh"

module axi_d_flipflop #(
    parameter integer C_S_AXI_DATA_WIDTH = 32,
    parameter integer C_S_AXI_ADDR_WIDTH = 6,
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

    reg  [1:0]  mode_r;
    reg  [1:0]  viol_policy_r;
    reg         async_rst_sel_r;
    reg         ce_en_r;
    reg         soft_reset_p;
    reg         clear_cnt_p;
    reg         step_clk_p;
    reg         bounce_trig_p;

    reg         d_in_r;
    reg         en_in_r;
    reg         rst_in_r;
    reg         bounce_target_r;
    reg  [3:0]  setup_win_r;
    reg  [3:0]  hold_win_r;
    reg  [7:0]  stim_offset_r;
    reg         stim_d_r;
    reg         stim_arm_p;

    reg         evt_pop_p;
    reg         evt_clr_log_p;
    reg  [15:0] event_seq_r;

    wire        q_w;
    wire        q_n_w;
    wire        master_q_w;
    wire        slave_q_w;
    wire        viol_flag_w;
    wire        cdc_flag_w;
    wire        changed_w;
    wire [31:0] viol_cnt_w;
    wire [31:0] cdc_cnt_w;
    wire [31:0] change_cnt_w;
    wire [15:0] status_word_w;
    wire        stim_busy_w, stim_done_w, stim_su_w, stim_ho_w, stim_q_w;

    wire        evt_wr_en_w;
    wire [31:0] evt_wr_data_w;
    wire [31:0] evt_time_now_w;
    wire [31:0] evt_head_ts_w;
    wire [31:0] evt_head_data_w;
    wire [6:0]  evt_count_w;
    wire        evt_overflow_w;
    wire [15:0] evt_dropped_w;
    wire [31:0] evt_status_w;    // EVT_STATUS aus common/rtl/evt_log.v (overflow ab 0x18040000 auf Bit 15)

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
            mode_r          <= 2'd0;
            viol_policy_r   <= 2'd0;
            async_rst_sel_r <= 1'b0;
            ce_en_r         <= 1'b0;
            soft_reset_p    <= 1'b0;
            clear_cnt_p     <= 1'b0;
            step_clk_p      <= 1'b0;
            bounce_trig_p   <= 1'b0;
            d_in_r          <= 1'b0;
            en_in_r         <= 1'b0;
            rst_in_r        <= 1'b0;
            bounce_target_r <= 1'b0;
            setup_win_r     <= 4'd0;
            hold_win_r      <= 4'd0;
            evt_pop_p       <= 1'b0;
            evt_clr_log_p   <= 1'b0;
            event_seq_r     <= 16'd0;
            stim_offset_r   <= 8'd0;
            stim_d_r        <= 1'b0;
            stim_arm_p      <= 1'b0;
        end else begin
            soft_reset_p  <= 1'b0;
            clear_cnt_p   <= 1'b0;
            step_clk_p    <= 1'b0;
            bounce_trig_p <= 1'b0;
            evt_pop_p     <= 1'b0;
            evt_clr_log_p <= 1'b0;
            stim_arm_p    <= 1'b0;

            if (evt_wr_en_w) begin
                event_seq_r <= event_seq_r + 16'd1;
            end

            if (slv_reg_wren) begin
                case (axi_awaddr[5:2])
                    4'h0: begin // 0x00 REG_CTRL
                        if (S_AXI_WSTRB[0]) begin
                            mode_r          <= S_AXI_WDATA[1:0];
                            viol_policy_r   <= S_AXI_WDATA[3:2];
                            async_rst_sel_r <= S_AXI_WDATA[4];
                            ce_en_r         <= S_AXI_WDATA[5];
                            soft_reset_p    <= S_AXI_WDATA[6];
                            clear_cnt_p     <= S_AXI_WDATA[7];
                        end
                        if (S_AXI_WSTRB[1]) begin
                            step_clk_p      <= S_AXI_WDATA[8];
                            bounce_trig_p   <= S_AXI_WDATA[9];
                        end
                    end
                    4'h1: begin // 0x04 REG_INPUTS
                        if (S_AXI_WSTRB[0]) begin
                            d_in_r          <= S_AXI_WDATA[0];
                            en_in_r         <= S_AXI_WDATA[1];
                            rst_in_r        <= S_AXI_WDATA[2];
                            bounce_target_r <= S_AXI_WDATA[3];
                            setup_win_r     <= S_AXI_WDATA[7:4];
                        end
                        if (S_AXI_WSTRB[1]) begin
                            hold_win_r      <= S_AXI_WDATA[11:8];
                        end
                    end
                    4'hD: begin // 0x34 REG_STIM: [7:0] offset, [8] D-Ziel, W1P [9] arm
                        if (S_AXI_WSTRB[0]) stim_offset_r <= S_AXI_WDATA[7:0];
                        if (S_AXI_WSTRB[1]) begin
                            stim_d_r   <= S_AXI_WDATA[8];
                            stim_arm_p <= S_AXI_WDATA[9];
                        end
                    end
                    4'hB: begin // 0x2C EVT_CTRL
                        if (S_AXI_WSTRB[0]) begin
                            evt_pop_p       <= S_AXI_WDATA[0];
                            evt_clr_log_p   <= S_AXI_WDATA[1];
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
                case (axi_araddr[5:2])
                    4'h0: axi_rdata <= {26'd0, ce_en_r, async_rst_sel_r, viol_policy_r, mode_r};
                    4'h1: axi_rdata <= {20'd0, hold_win_r, setup_win_r, bounce_target_r, rst_in_r, en_in_r, d_in_r};
                    4'h2: axi_rdata <= {event_seq_r, status_word_w};
                    4'h3: axi_rdata <= viol_cnt_w;
                    4'h4: axi_rdata <= cdc_cnt_w;
                    4'h5: axi_rdata <= change_cnt_w;
                    4'h6: axi_rdata <= `D_FLIPFLOP_HW_VERSION;
                    4'h7: axi_rdata <= usr_access_data_w;
                    4'h8: axi_rdata <= evt_status_w;
                    4'h9: axi_rdata <= evt_head_ts_w;
                    4'hA: axi_rdata <= evt_head_data_w;
                    4'hB: axi_rdata <= 32'd0;
                    4'hC: axi_rdata <= evt_time_now_w;
                    4'hD: axi_rdata <= {23'd0, stim_d_r, stim_offset_r};
                    4'hE: axi_rdata <= {16'd0, stim_offset_r, 3'd0, stim_q_w, stim_ho_w, stim_su_w, stim_busy_w, stim_done_w};
                    default: axi_rdata <= 32'd0;
                endcase
            end else if (S_AXI_RREADY && axi_rvalid) begin
                axi_rvalid <= 1'b0;
            end
        end
    end

    d_flipflop_core #(.SIM_MODE(SIM_MODE)) u_core (
        .clk(S_AXI_ACLK),
        .rst_n(S_AXI_ARESETN),
        .soft_reset(soft_reset_p),
        .clear_cnt(clear_cnt_p),
        .step_clk(step_clk_p),
        .bounce_trig(bounce_trig_p),
        .mode(mode_r),
        .viol_policy(viol_policy_r),
        .async_rst_sel(async_rst_sel_r),
        .ce_en(ce_en_r),
        .d_in(d_in_r),
        .en_in(en_in_r),
        .rst_in(rst_in_r),
        .bounce_target(bounce_target_r),
        .setup_win(setup_win_r),
        .hold_win(hold_win_r),
        .q(q_w),
        .q_n(q_n_w),
        .master_q(master_q_w),
        .slave_q(slave_q_w),
        .viol_flag(viol_flag_w),
        .cdc_flag(cdc_flag_w),
        .changed(changed_w),
        .viol_cnt(viol_cnt_w),
        .cdc_cnt(cdc_cnt_w),
        .change_cnt(change_cnt_w),
        .status_word(status_word_w),
        .stim_arm(stim_arm_p),
        .stim_offset(stim_offset_r),
        .stim_d(stim_d_r),
        .stim_busy(stim_busy_w),
        .stim_done(stim_done_w),
        .stim_su(stim_su_w),
        .stim_ho(stim_ho_w),
        .stim_q(stim_q_w)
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
