`timescale 1ns / 1ps
`include "version.vh"
// axi_bbtpl.v - AXI4-Lite-Geruest der Grundbaustein-Vorlage
// Registerkarte (32 Bit, Basis 0x43C00000):
//   0x00 CTRL     [0] run, [6] soft_reset W1P, [7] clear_cnt W1P, [8] step W1P, [16:12] div
//   0x04 INPUTS   [15:0] x (AXI-Wert), [31:16] mask (1 = Bit kommt vom Auto-Zaehler)
//   0x08 STATUS   [15:0] y (registriert), [31:16] event_seq
//   0x0C ERR_CNT  Takte mit err = 1
//   0x10 APPLIED  [15:0] x wie am Kern, [31:16] Auto-Zaehler
//   0x14 LA_CFG   [7:0] cfg an den Kern
//   0x18 VERSION, 0x1C BUILD_TS, 0x20..0x2C EVT_*, 0x30 TIME_NOW (wie 18)
//   0x34 AUX      Kern-Ausgang aux, 0x38 AUTO_CNT (32 Bit)
//   0x3C SNAP     [31:16] x_d, [15:0] y_r - zusammengehoerig, in einem Zugriff
//                 (y_r entsteht aus dem x_r des Vortakts = x_d)
// Auto-Zaehler: tick alle 2^div Takte (run) oder einmal per step. Die Bits
// des Zaehlers werden der Reihe nach auf die gesetzten mask-Bits verteilt
// (wie PDEP): mask = 0x0030 -> Zaehler[1:0] landet auf x[5:4].
module axi_bbtpl #(
    parameter integer C_S_AXI_DATA_WIDTH = 32,
    parameter integer C_S_AXI_ADDR_WIDTH = 6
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
    output wire [7:0]                          la          // PMOD J13 -> DSLogic
);
    wire clk = S_AXI_ACLK;

    reg  [C_S_AXI_ADDR_WIDTH-1:0] axi_awaddr;
    reg                           axi_awready, axi_wready, axi_bvalid;
    reg  [C_S_AXI_ADDR_WIDTH-1:0] axi_araddr;
    reg                           axi_arready, axi_rvalid;
    reg  [C_S_AXI_DATA_WIDTH-1:0] axi_rdata;

    // Steuerregister
    reg         run_r;
    reg  [4:0]  div_r;
    reg  [15:0] x_in_r, mask_r;
    reg  [7:0]  cfg_r;
    reg         soft_reset_p, clear_cnt_p, step_p, evt_pop_p, evt_clr_log_p;

    // Datenpfad
    reg  [31:0] pre_cnt, auto_cnt, err_cnt;
    reg  [15:0] x_r, y_r, x_d;
    reg         err_r, trig_r;
    reg  [2:0]  arm_sr;          // Events erst 3 Takte nach (soft_)reset
    reg  [1:0]  run_d;           // run + 2 Takte: Zaehler -> x_r -> y_r laeuft nach
    reg  [15:0] x_next;
    reg  [15:0] event_seq_r;
    reg  [4:0]  k;
    integer     i;

    wire [15:0] y_w;
    wire        err_w;
    wire [31:0] aux_w;
    wire [6:0]  la_w;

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
    assign S_AXI_BRESP   = 2'b00;
    assign S_AXI_BVALID  = axi_bvalid;
    assign S_AXI_ARREADY = axi_arready;
    assign S_AXI_RDATA   = axi_rdata;
    assign S_AXI_RRESP   = 2'b00;
    assign S_AXI_RVALID  = axi_rvalid;

    wire slv_reg_wren = axi_wready && S_AXI_WVALID && axi_awready && S_AXI_AWVALID;
    wire slv_reg_rden = axi_arready && S_AXI_ARVALID && !axi_rvalid;

    always @(posedge clk) begin
        if (!S_AXI_ARESETN) begin
            axi_awaddr <= {C_S_AXI_ADDR_WIDTH{1'b0}};
            axi_awready <= 1'b0; axi_wready <= 1'b0; axi_bvalid <= 1'b0;
        end else begin
            axi_awready <= !axi_awready && S_AXI_AWVALID && S_AXI_WVALID;
            if (!axi_awready && S_AXI_AWVALID && S_AXI_WVALID) axi_awaddr <= S_AXI_AWADDR;
            axi_wready  <= !axi_wready && S_AXI_WVALID && S_AXI_AWVALID;
            if (slv_reg_wren && !axi_bvalid)        axi_bvalid <= 1'b1;
            else if (S_AXI_BREADY && axi_bvalid)    axi_bvalid <= 1'b0;
        end
    end

    // Schreibregister; W1P-Bits (Puls 1 Takt) lesen 0
    always @(posedge clk) begin
        soft_reset_p <= 1'b0; clear_cnt_p <= 1'b0; step_p <= 1'b0;
        evt_pop_p <= 1'b0; evt_clr_log_p <= 1'b0;
        if (!S_AXI_ARESETN || soft_reset_p) begin
            run_r <= 1'b0; div_r <= 5'd0; x_in_r <= 16'd0; mask_r <= 16'd0; cfg_r <= 8'd0;
        end else if (slv_reg_wren) begin
            case (axi_awaddr[5:2])
                4'h0: begin
                    if (S_AXI_WSTRB[0]) begin
                        run_r        <= S_AXI_WDATA[0];
                        soft_reset_p <= S_AXI_WDATA[6];
                        clear_cnt_p  <= S_AXI_WDATA[7];
                    end
                    if (S_AXI_WSTRB[1]) begin
                        step_p       <= S_AXI_WDATA[8];
                        div_r[3:0]   <= S_AXI_WDATA[15:12];
                    end
                    if (S_AXI_WSTRB[2]) div_r[4] <= S_AXI_WDATA[16];
                end
                4'h1: begin
                    if (S_AXI_WSTRB[0]) x_in_r[7:0]   <= S_AXI_WDATA[7:0];
                    if (S_AXI_WSTRB[1]) x_in_r[15:8]  <= S_AXI_WDATA[15:8];
                    if (S_AXI_WSTRB[2]) mask_r[7:0]   <= S_AXI_WDATA[23:16];
                    if (S_AXI_WSTRB[3]) mask_r[15:8]  <= S_AXI_WDATA[31:24];
                end
                4'h5: if (S_AXI_WSTRB[0]) cfg_r <= S_AXI_WDATA[7:0];
                4'hB: if (S_AXI_WSTRB[0]) begin
                    evt_pop_p     <= S_AXI_WDATA[0];
                    evt_clr_log_p <= S_AXI_WDATA[1];
                end
                default: ;
            endcase
        end
    end

    // Auto-Zaehler und Eingangsregister x_r
    // Maske einmal je Takt registriert: Schieber und Subtraktion liegen so nicht
    // im Pfad div_r -> tick -> CE von auto_cnt (war der kritische Pfad, 9 Stufen)
    reg  [31:0] div_mask_r;
    always @(posedge clk) div_mask_r <= (32'd1 << div_r) - 32'd1;
    wire        tick     = step_p || (run_r && ((pre_cnt & div_mask_r) == 32'd0));

    always @(*) begin   // PDEP: Zaehlerbits der Reihe nach auf die mask-Bits
        k = 5'd0;
        for (i = 0; i < 16; i = i + 1) begin
            x_next[i] = mask_r[i] ? auto_cnt[k] : x_in_r[i];
            k = k + {4'd0, mask_r[i]};
        end
    end

    always @(posedge clk) begin
        if (!S_AXI_ARESETN || soft_reset_p) begin
            pre_cnt <= 32'd0; auto_cnt <= 32'd0; err_cnt <= 32'd0;
            x_r <= 16'd0; y_r <= 16'd0; x_d <= 16'd0; err_r <= 1'b0; trig_r <= 1'b0;
            event_seq_r <= 16'd0; arm_sr <= 3'd0; run_d <= 2'd0;
        end else begin
            arm_sr  <= {arm_sr[1:0], 1'b1};
            run_d   <= {run_d[0], run_r};
            pre_cnt <= pre_cnt + 32'd1;
            if (clear_cnt_p)  auto_cnt <= 32'd0;
            else if (tick)    auto_cnt <= auto_cnt + 32'd1;
            x_r    <= x_next;
            x_d    <= x_r;               // gleicher Takt wie y_r <= y_w(x_r)
            trig_r <= (x_next != x_r);   // steigt mit der Aenderung von x_r
            y_r    <= y_w;
            err_r  <= err_w;
            if (clear_cnt_p)  err_cnt <= 32'd0;
            else if (err_r)   err_cnt <= err_cnt + 32'd1;
            if (evt_wr_en_w)  event_seq_r <= event_seq_r + 16'd1;
        end
    end

    always @(posedge clk) begin
        if (!S_AXI_ARESETN) begin
            axi_araddr <= {C_S_AXI_ADDR_WIDTH{1'b0}};
            axi_arready <= 1'b0; axi_rvalid <= 1'b0; axi_rdata <= 32'd0;
        end else begin
            axi_arready <= !axi_arready && S_AXI_ARVALID;
            if (!axi_arready && S_AXI_ARVALID) axi_araddr <= S_AXI_ARADDR;
            if (slv_reg_rden) begin
                axi_rvalid <= 1'b1;
                case (axi_araddr[5:2])
                    4'h0: axi_rdata <= {15'd0, div_r[4], div_r[3:0], 11'd0, run_r};
                    4'h1: axi_rdata <= {mask_r, x_in_r};
                    4'h2: axi_rdata <= {event_seq_r, y_r};
                    4'h3: axi_rdata <= err_cnt;
                    4'h4: axi_rdata <= {auto_cnt[15:0], x_r};
                    4'h5: axi_rdata <= {24'd0, cfg_r};
                    4'h6: axi_rdata <= `BBTPL_HW_VERSION;
                    4'h7: axi_rdata <= usr_access_data_w;
                    4'h8: axi_rdata <= evt_status_w;
                    4'h9: axi_rdata <= evt_head_ts_w;
                    4'hA: axi_rdata <= evt_head_data_w;
                    4'hC: axi_rdata <= evt_time_now_w;
                    4'hD: axi_rdata <= aux_w;
                    4'hE: axi_rdata <= auto_cnt;
                    4'hF: axi_rdata <= {x_d, y_r};
                    default: axi_rdata <= 32'd0;
                endcase
            end else if (S_AXI_RREADY && axi_rvalid) begin
                axi_rvalid <= 1'b0;
            end
        end
    end

    (* keep_hierarchy = "yes" *)   // Kerngrenze erhalten: cells.rpt zaehlt nur den Kern
    bbtpl_core u_core (
        .clk(clk), .rst_n(S_AXI_ARESETN && !soft_reset_p), .tick(tick),
        .x(x_r), .cfg(cfg_r),
        .y(y_w), .err(err_w), .aux(aux_w), .la(la_w)
    );

    assign la = {trig_r, la_w};

    // Events: bei laufendem Zaehler nur err (sonst laeuft die FIFO ueber)
    evt_detect u_evt_detect (
        .clk(clk), .rst_n(S_AXI_ARESETN),
        .arm_in(arm_sr[2] && !soft_reset_p),
        .status_16((run_r || run_d != 2'd0) ? {15'd0, err_r} : y_r),
        .event_seq(event_seq_r),
        .wr_en(evt_wr_en_w), .wr_data(evt_wr_data_w)
    );

    evt_log #(.TS_W(32), .DATA_W(32), .DEPTH(64), .DROP_W(16), .ASYNC_RST(0)) u_evt_log (
        .clk(clk), .rst_n(S_AXI_ARESETN && !soft_reset_p),
        .wr_en(evt_wr_en_w), .wr_data(evt_wr_data_w),
        .pop_en(evt_pop_p), .clr_log(evt_clr_log_p),
        .time_now(evt_time_now_w), .head_ts(evt_head_ts_w), .head_data(evt_head_data_w),
        .count(evt_count_w), .overflow(evt_overflow_w), .dropped_cnt(evt_dropped_w),
        .status_word(evt_status_w)
    );
endmodule
