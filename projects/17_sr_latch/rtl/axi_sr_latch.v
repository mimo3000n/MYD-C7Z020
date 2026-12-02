`timescale 1ns / 1ps
`include "version.vh"

module axi_sr_latch #(
    parameter integer C_S_AXI_DATA_WIDTH = 32,
    parameter integer C_S_AXI_ADDR_WIDTH = 6,
    parameter integer SIM_MODE           = 0
) (
    input  wire                          S_AXI_ACLK,
    input  wire                          S_AXI_ARESETN,

    input  wire [C_S_AXI_ADDR_WIDTH-1:0] S_AXI_AWADDR,
    input  wire [2:0]                    S_AXI_AWPROT,
    input  wire                          S_AXI_AWVALID,
    output wire                          S_AXI_AWREADY,

    input  wire [C_S_AXI_DATA_WIDTH-1:0] S_AXI_WDATA,
    input  wire [3:0]                    S_AXI_WSTRB,
    input  wire                          S_AXI_WVALID,
    output wire                          S_AXI_WREADY,

    output wire [1:0]                    S_AXI_BRESP,
    output wire                          S_AXI_BVALID,
    input  wire                          S_AXI_BREADY,

    input  wire [C_S_AXI_ADDR_WIDTH-1:0] S_AXI_ARADDR,
    input  wire [2:0]                    S_AXI_ARPROT,
    input  wire                          S_AXI_ARVALID,
    output wire                          S_AXI_ARREADY,

    output wire [C_S_AXI_DATA_WIDTH-1:0] S_AXI_RDATA,
    output wire [1:0]                    S_AXI_RRESP,
    output wire                          S_AXI_RVALID,
    input  wire                          S_AXI_RREADY
);

    localparam [31:0] REG_VERSION_VAL = `SR_LATCH_HW_VERSION;

    // AXI4-Lite Handshake-Register
    reg [C_S_AXI_ADDR_WIDTH-1:0] axi_awaddr;
    reg                          axi_awready;
    reg                          axi_wready;
    reg [1:0]                    axi_bresp;
    reg                          axi_bvalid;
    reg [C_S_AXI_ADDR_WIDTH-1:0] axi_araddr;
    reg                          axi_arready;
    reg [C_S_AXI_DATA_WIDTH-1:0] axi_rdata;
    reg [1:0]                    axi_rresp;
    reg                          axi_rvalid;
    reg                          aw_en;

    assign S_AXI_AWREADY = axi_awready;
    assign S_AXI_WREADY  = axi_wready;
    assign S_AXI_BRESP   = axi_bresp;
    assign S_AXI_BVALID  = axi_bvalid;
    assign S_AXI_ARREADY = axi_arready;
    assign S_AXI_RDATA   = axi_rdata;
    assign S_AXI_RRESP   = axi_rresp;
    assign S_AXI_RVALID  = axi_rvalid;

    // Steuer- und Eingangsregister
    reg [1:0] mode_reg;
    reg [1:0] race_policy_reg;
    reg       s_reg;
    reg       r_reg;
    reg       en_reg;
    reg       bounce_target_reg;

    // W1P-Impulse (1 Takt)
    reg       soft_reset_pulse;
    reg       clear_cnt_pulse;
    reg       bounce_trig_pulse;

    // Core-Ausgaenge
    wire        q_w;
    wire        q_n_w;
    wire        q_prev_w;
    wire        invalid_w;
    wire        race_flag_w;
    wire        changed_w;
    wire [2:0]  last_op_w;
    wire        bounce_active_w;
    wire        s_eff_w;
    wire        r_eff_w;
    wire        en_eff_w;
    wire [15:0] event_seq_w;
    wire [31:0] change_cnt_w;
    wire [31:0] invalid_cnt_w;
    wire [31:0] race_cnt_w;

    sr_latch_core #(
        .SIM_MODE (SIM_MODE)
    ) u_core (
        .clk           (S_AXI_ACLK),
        .rst_n         (S_AXI_ARESETN),
        .soft_reset    (soft_reset_pulse),
        .clear_cnt     (clear_cnt_pulse),
        .mode          (mode_reg),
        .race_policy   (race_policy_reg),
        .s_in          (s_reg),
        .r_in          (r_reg),
        .en_in         (en_reg),
        .bounce_trig   (bounce_trig_pulse),
        .bounce_target (bounce_target_reg),
        .q             (q_w),
        .q_n           (q_n_w),
        .q_prev        (q_prev_w),
        .invalid       (invalid_w),
        .race_flag     (race_flag_w),
        .changed       (changed_w),
        .last_op       (last_op_w),
        .bounce_active (bounce_active_w),
        .s_eff         (s_eff_w),
        .r_eff         (r_eff_w),
        .en_eff        (en_eff_w),
        .event_seq     (event_seq_w),
        .change_cnt    (change_cnt_w),
        .invalid_cnt   (invalid_cnt_w),
        .race_cnt      (race_cnt_w)
    );


    wire        evt_wr_en;
    wire [31:0] evt_wr_data;
    wire [6:0]  evt_count;
    wire        evt_overflow;
    wire [15:0] evt_dropped;
    wire [31:0] evt_status;      // EVT_STATUS aus common/rtl/evt_log.v (gleiches Layout wie bisher)
    wire [31:0] evt_ts;
    wire [31:0] evt_data;
    wire [31:0] time_now;
    reg         evt_pop_p;
    reg         evt_clr_p;

    evt_detect u_evt_detect (
        .clk(S_AXI_ACLK), .rst_n(S_AXI_ARESETN),
        .status_15(status_word[14:0]), .event_seq(status_word[31:16]),
        .wr_en(evt_wr_en), .wr_data(evt_wr_data)
    );

    evt_log #(
        .TS_W(32), .DATA_W(32), .DEPTH(64), .DROP_W(16), .ASYNC_RST(0)
    ) u_evt_log (
        .clk(S_AXI_ACLK), .rst_n(S_AXI_ARESETN),
        .wr_en(evt_wr_en), .wr_data(evt_wr_data),
        .pop_en(evt_pop_p), .clr_log(evt_clr_p),
        .time_now(time_now), .head_ts(evt_ts), .head_data(evt_data),
        .count(evt_count), .overflow(evt_overflow), .dropped_cnt(evt_dropped),
        .status_word(evt_status)
    );
    wire slv_reg_wren = axi_wready && S_AXI_WVALID && axi_awready && S_AXI_AWVALID;
    wire slv_reg_rden = axi_arready && S_AXI_ARVALID && ~axi_rvalid;

    // Hardware-Build-Zeitstempel (Xilinx USR_ACCESSE2 -> Offset 0x1C)
    wire [31:0] build_ts_data;
`ifdef USE_USR_ACCESSE2
    USR_ACCESSE2 u_usr_access (
        .CFGCLK   (),
        .DATA     (build_ts_data),
        .DATAVALID()
    );
`else
    // Simulations-/Yosys-Fallback: 2026-11-30 12:34:56 (Xilinx USR_ACCESS Format)
    assign build_ts_data = {5'd30, 4'd11, 6'd26, 5'd12, 6'd34, 6'd56};
`endif

    // Write Address Ready
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            axi_awready <= 1'b0;
            aw_en       <= 1'b1;
            axi_awaddr  <= {C_S_AXI_ADDR_WIDTH{1'b0}};
        end else begin
            if (~axi_awready && S_AXI_AWVALID && S_AXI_WVALID && aw_en) begin
                axi_awready <= 1'b1;
                aw_en       <= 1'b0;
                axi_awaddr  <= S_AXI_AWADDR;
            end else if (S_AXI_BREADY && axi_bvalid) begin
                aw_en       <= 1'b1;
                axi_awready <= 1'b0;
            end else begin
                axi_awready <= 1'b0;
            end
        end
    end

    // Write Data Ready
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            axi_wready <= 1'b0;
        end else begin
            if (~axi_wready && S_AXI_WVALID && S_AXI_AWVALID && aw_en)
                axi_wready <= 1'b1;
            else
                axi_wready <= 1'b0;
        end
    end

    // Write Response
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            axi_bvalid <= 1'b0;
            axi_bresp  <= 2'b00;
        end else begin
            if (slv_reg_wren && ~axi_bvalid) begin
                axi_bvalid <= 1'b1;
                axi_bresp  <= 2'b00;
            end else if (S_AXI_BREADY && axi_bvalid) begin
                axi_bvalid <= 1'b0;
            end
        end
    end

    // Register-Schreiblogik
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            mode_reg          <= 2'd0;
            race_policy_reg   <= 2'd0;
            s_reg             <= 1'b0;
            r_reg             <= 1'b0;
            en_reg            <= 1'b1;
            bounce_target_reg <= 1'b0;
            soft_reset_pulse  <= 1'b0;
            clear_cnt_pulse   <= 1'b0;
            bounce_trig_pulse <= 1'b0;
            evt_pop_p         <= 1'b0;
            evt_clr_p         <= 1'b0;
        end else begin
            // W1P automatisch loeschen
            soft_reset_pulse  <= 1'b0;
            clear_cnt_pulse   <= 1'b0;
            bounce_trig_pulse <= 1'b0;
            evt_pop_p         <= 1'b0;
            evt_clr_p         <= 1'b0;

            if (slv_reg_wren && S_AXI_WSTRB[0]) begin
                case (axi_awaddr[5:2])
                    4'd0: begin // 0x00 REG_CTRL
                        mode_reg        <= S_AXI_WDATA[1:0];
                        race_policy_reg <= S_AXI_WDATA[3:2];
                        clear_cnt_pulse <= S_AXI_WDATA[5];

                        // Bei Moduswechsel oder soft_reset: atomar Haltepegel + INIT setzen
                        if (S_AXI_WDATA[4] || (S_AXI_WDATA[1:0] != mode_reg)) begin
                            soft_reset_pulse  <= 1'b1;
                            s_reg             <= (S_AXI_WDATA[1:0] == 2'd1) ? 1'b1 : 1'b0;
                            r_reg             <= (S_AXI_WDATA[1:0] == 2'd1) ? 1'b1 : 1'b0;
                            en_reg            <= 1'b1;
                            bounce_trig_pulse <= 1'b0;
            evt_pop_p         <= 1'b0;
            evt_clr_p         <= 1'b0;
                        end else begin
                            if (S_AXI_WDATA[6]) begin
                                // sim_release: S & R in 1 Takt auf HOLD setzen
                                s_reg <= (S_AXI_WDATA[1:0] == 2'd1) ? 1'b1 : 1'b0;
                                r_reg <= (S_AXI_WDATA[1:0] == 2'd1) ? 1'b1 : 1'b0;
                            end
                            bounce_trig_pulse <= S_AXI_WDATA[7];
                        end
                    end
                    4'd1: begin // 0x04 REG_INPUTS
                        s_reg             <= S_AXI_WDATA[0];
                        r_reg             <= S_AXI_WDATA[1];
                        en_reg            <= S_AXI_WDATA[2];
                        bounce_target_reg <= S_AXI_WDATA[3];
                    end
                    4'd11: begin // 0x2C REG_EVT_CTRL (W1P)
                        evt_pop_p <= S_AXI_WDATA[0];
                        evt_clr_p <= S_AXI_WDATA[1];
                    end
                    default: ;
                endcase
            end
        end
    end

    // Read Address Ready
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            axi_arready <= 1'b0;
            axi_araddr  <= {C_S_AXI_ADDR_WIDTH{1'b0}};
        end else begin
            if (~axi_arready && S_AXI_ARVALID) begin
                axi_arready <= 1'b1;
                axi_araddr  <= S_AXI_ARADDR;
            end else begin
                axi_arready <= 1'b0;
            end
        end
    end

    // Read Data Multiplexer
    wire [31:0] status_word = {
        event_seq_w,        // [31:16]
        1'b0,               // [15]
        en_eff_w,           // [14]
        r_eff_w,            // [13]
        s_eff_w,            // [12]
        bounce_active_w,    // [11]
        mode_reg,           // [10:9]
        last_op_w,          // [8:6]
        changed_w,          // [5]
        race_flag_w,        // [4]
        invalid_w,          // [3]
        q_prev_w,           // [2]
        q_n_w,              // [1]
        q_w                 // [0]
    };

    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            axi_rvalid <= 1'b0;
            axi_rresp  <= 2'b00;
            axi_rdata  <= 32'd0;
        end else begin
            if (slv_reg_rden) begin
                axi_rvalid <= 1'b1;
                axi_rresp  <= 2'b00;
                case (axi_araddr[5:2])
                    4'd0:    axi_rdata <= {28'd0, race_policy_reg, mode_reg};
                    4'd1:    axi_rdata <= {28'd0, bounce_target_reg, en_reg, r_reg, s_reg};
                    4'd2:    axi_rdata <= status_word;
                    4'd3:    axi_rdata <= change_cnt_w;
                    4'd4:    axi_rdata <= invalid_cnt_w;
                    4'd5:    axi_rdata <= race_cnt_w;
                    4'd6:    axi_rdata <= REG_VERSION_VAL;
                    4'd7: axi_rdata <= build_ts_data;
                    4'd8 : axi_rdata <= evt_status;
                    4'd9 : axi_rdata <= evt_ts;
                    4'd10: axi_rdata <= evt_data;
                    4'd11: axi_rdata <= 32'd0;
                    4'd12: axi_rdata <= time_now;
                    default: axi_rdata <= 32'd0;
                endcase
            end else if (axi_rvalid && S_AXI_RREADY) begin
                axi_rvalid <= 1'b0;
            end
        end
    end

endmodule
