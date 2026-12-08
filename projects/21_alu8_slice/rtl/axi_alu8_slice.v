`timescale 1ns / 1ps
`include "version.vh"
// axi_alu8_slice.v - AXI4-Lite-Registerbank fuer 21_alu8_slice (Stufe 1)
// Registerkarte: docs/ bzw. Kommentar an jedem case-Zweig. BIST auf derselben
// Kern-Instanz: solange st_busy, treibt alu_selftest die Kern-Eingaenge; Anzeige
// (RESULT/FLAGS/STATUS) und Event-Log bleiben auf dem letzten manuellen Stand.

module axi_alu8_slice #(
    parameter integer C_S_AXI_DATA_WIDTH = 32,
    parameter integer C_S_AXI_ADDR_WIDTH = 7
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

    // ---------------- AXI4-Lite Handshake (wie 18) ----------------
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

    // ---------------- Register ----------------
    reg  [7:0]  a_r, b_r;
    reg  [3:0]  op_r;
    reg         cin_r;
    reg  [2:0]  model_r;          // 0 = Verhalten; 1..7 reserviert (Stufe 2/3)
    reg  [15:0] opmask_r;
    reg  [1:0]  inj_mode_r;
    reg  [3:0]  inj_sel_r;
    reg         soft_reset_p, st_start_p, st_abort_p;
    reg         evt_pop_p, evt_clr_log_p;
    reg  [15:0] event_seq_r;

    // Anzeige: letzter manueller Stand des Kerns
    reg  [7:0]  disp_r;
    reg  [14:0] disp_flags;       // Layout wie FLAGS[14:0]
    reg  [3:0]  disp_op;

    wire        st_rst_n = S_AXI_ARESETN && !soft_reset_p;

    // ---------------- Kern + Selbsttest ----------------
    wire        st_busy, st_done, st_pass, st_aborted, t_cin;
    wire [7:0]  t_a, t_b;
    wire [3:0]  t_op;
    wire [31:0] st_err_cnt, st_first_out, st_sig, st_vec_cnt;
    wire [15:0] st_err_map;
    wire [20:0] st_first_in;

    wire [7:0]  c_a   = st_busy ? t_a   : a_r;
    wire [7:0]  c_b   = st_busy ? t_b   : b_r;
    wire [3:0]  c_op  = st_busy ? t_op  : op_r;
    wire        c_cin = st_busy ? t_cin : cin_r;
    wire [7:0]  k_r;
    wire [3:0]  k_flags, k_upd;
    wire        k_h, k_p_lo, k_g_lo, k_p_hi, k_g_hi, k_z_lo, k_z_hi;

    (* keep_hierarchy = "yes" *)
    alu8_slice_core u_core (
        .a(c_a), .b(c_b), .op(c_op), .cin(c_cin),
        .r(k_r), .flags(k_flags), .upd(k_upd), .h(k_h),
        .p_lo(k_p_lo), .g_lo(k_g_lo), .p_hi(k_p_hi), .g_hi(k_g_hi),
        .z_lo(k_z_lo), .z_hi(k_z_hi)
    );

    (* keep_hierarchy = "yes" *)
    alu_selftest u_st (
        .clk(S_AXI_ACLK), .rst_n(st_rst_n), .start(st_start_p), .abort(st_abort_p),
        .opmask(opmask_r), .inj_mode(inj_mode_r), .inj_sel(inj_sel_r),
        .busy(st_busy), .done(st_done), .pass(st_pass), .aborted(st_aborted),
        .t_a(t_a), .t_b(t_b), .t_op(t_op), .t_cin(t_cin),
        .d_r(k_r), .d_flags(k_flags), .d_upd(k_upd),
        .err_cnt(st_err_cnt), .err_map(st_err_map), .first_in(st_first_in),
        .first_out(st_first_out), .sig(st_sig), .vec_cnt(st_vec_cnt)
    );

    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            disp_r <= 8'd0; disp_flags <= 15'd0; disp_op <= 4'd0;
        end else if (!st_busy) begin
            disp_r     <= k_r;
            disp_op    <= op_r;
            disp_flags <= {k_z_hi, k_z_lo, k_g_hi, k_p_hi, k_g_lo, k_p_lo, k_h, k_upd, k_flags};
        end
    end

    wire [15:0] status_word_w = {disp_flags[3:0], disp_op, disp_r};

    // ---------------- Event-Log (nur manueller Pfad) ----------------
    wire        evt_wr_en_w;
    wire [31:0] evt_wr_data_w, evt_time_now_w, evt_head_ts_w, evt_head_data_w, evt_status_w;
    wire [6:0]  evt_count_w;
    wire        evt_overflow_w;
    wire [15:0] evt_dropped_w;

    evt_detect u_evt_detect (
        .clk(S_AXI_ACLK),
        .rst_n(S_AXI_ARESETN),
        .arm_in(st_rst_n && !st_busy),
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
        .rst_n(st_rst_n),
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

    // ---------------- Schreibkanal ----------------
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
            a_r <= 8'd0; b_r <= 8'd0; op_r <= 4'd0; cin_r <= 1'b0; model_r <= 3'd0;
            opmask_r <= 16'hFFFF; inj_mode_r <= 2'd0; inj_sel_r <= 4'd0;
            soft_reset_p <= 1'b0; st_start_p <= 1'b0; st_abort_p <= 1'b0;
            evt_pop_p <= 1'b0; evt_clr_log_p <= 1'b0; event_seq_r <= 16'd0;
        end else begin
            soft_reset_p  <= 1'b0;
            st_start_p    <= 1'b0;
            st_abort_p    <= 1'b0;
            evt_pop_p     <= 1'b0;
            evt_clr_log_p <= 1'b0;

            if (evt_wr_en_w) event_seq_r <= event_seq_r + 16'd1;

            if (slv_reg_wren) begin
                case (axi_awaddr[6:2])
                    5'h00: if (S_AXI_WSTRB[0]) begin   // 0x00 CTRL
                        soft_reset_p <= S_AXI_WDATA[0];
                        st_start_p   <= S_AXI_WDATA[2];
                        st_abort_p   <= S_AXI_WDATA[3];
                        model_r      <= S_AXI_WDATA[6:4];
                    end
                    5'h01: begin                       // 0x04 OPERANDS
                        if (S_AXI_WSTRB[0]) a_r <= S_AXI_WDATA[7:0];
                        if (S_AXI_WSTRB[1]) b_r <= S_AXI_WDATA[15:8];
                        if (S_AXI_WSTRB[2]) begin
                            op_r  <= S_AXI_WDATA[19:16];
                            cin_r <= S_AXI_WDATA[20];
                        end
                    end
                    5'h0B: if (S_AXI_WSTRB[0]) begin   // 0x2C EVT_CTRL
                        evt_pop_p     <= S_AXI_WDATA[0];
                        evt_clr_log_p <= S_AXI_WDATA[1];
                    end
                    5'h12: if (S_AXI_WSTRB[0]) begin   // 0x48 ST_INJECT
                        inj_mode_r <= S_AXI_WDATA[1:0];
                        inj_sel_r  <= S_AXI_WDATA[7:4];
                    end
                    5'h13: begin                       // 0x4C ST_OPMASK
                        if (S_AXI_WSTRB[0]) opmask_r[7:0]  <= S_AXI_WDATA[7:0];
                        if (S_AXI_WSTRB[1]) opmask_r[15:8] <= S_AXI_WDATA[15:8];
                    end
                    default: ;
                endcase
            end
        end
    end

    // ---------------- Lesekanal ----------------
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
                    5'h00: axi_rdata <= {25'd0, model_r, 4'd0};                    // CTRL
                    5'h01: axi_rdata <= {11'd0, cin_r, op_r, b_r, a_r};            // OPERANDS
                    5'h02: axi_rdata <= {24'd0, disp_r};                           // RESULT
                    5'h03: axi_rdata <= {17'd0, disp_flags};                       // FLAGS
                    5'h04: axi_rdata <= {event_seq_r, status_word_w};              // STATUS
                    5'h05: axi_rdata <= {st_err_map, 12'd0, st_aborted, st_pass, st_done, st_busy}; // ST_STATUS
                    5'h06: axi_rdata <= `ALU_HW_VERSION;
                    5'h07: axi_rdata <= usr_access_data_w;                         // BUILD_TS
                    5'h08: axi_rdata <= evt_status_w;
                    5'h09: axi_rdata <= evt_head_ts_w;
                    5'h0A: axi_rdata <= evt_head_data_w;
                    5'h0C: axi_rdata <= evt_time_now_w;
                    5'h0D: axi_rdata <= st_err_cnt;
                    5'h0E: axi_rdata <= {11'd0, st_first_in};
                    5'h0F: axi_rdata <= st_first_out;
                    5'h10: axi_rdata <= st_sig;
                    5'h11: axi_rdata <= {11'd0, t_cin, t_op, t_b, t_a};             // ST_PROGRESS
                    5'h12: axi_rdata <= {24'd0, inj_sel_r, 2'd0, inj_mode_r};       // ST_INJECT
                    5'h13: axi_rdata <= {16'd0, opmask_r};                         // ST_OPMASK
                    5'h14: axi_rdata <= st_vec_cnt;                                // ST_VEC_CNT
                    default: axi_rdata <= 32'd0;
                endcase
            end else if (S_AXI_RREADY && axi_rvalid) begin
                axi_rvalid <= 1'b0;
            end
        end
    end

endmodule
