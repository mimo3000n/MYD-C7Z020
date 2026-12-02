`timescale 1ns / 1ps

module evt_log #(
    parameter integer TS_W      = 32,
    parameter integer DATA_W    = 24,
    parameter integer DEPTH     = 64,
    parameter integer DROP_W    = 32,
    parameter integer ASYNC_RST = 0,
    parameter integer ADDR_W    = $clog2(DEPTH)
) (
    input  wire                clk,
    input  wire                rst_n,
    input  wire                wr_en,
    input  wire [DATA_W-1:0]   wr_data,
    input  wire                pop_en,
    input  wire                clr_log,
    output wire [TS_W-1:0]     time_now,
    output wire [TS_W-1:0]     head_ts,
    output wire [DATA_W-1:0]   head_data,
    output wire [ADDR_W:0]     count,
    output reg                 overflow,
    output reg  [DROP_W-1:0]   dropped_cnt,
    // Einheitliches EVT_STATUS-Wort fuer AXI 0x20 (Layout ab Projekt 17):
    // [ADDR_W:0] count, [15] overflow, [31:16] dropped (auf 16 Bit saturiert)
    output wire [31:0]         status_word
);
    generate
        if (DEPTH < 2) begin : gen_invalid_depth
            initial $fatal(1, "evt_log: DEPTH must be >= 2 (got %0d)", DEPTH);
        end
        if (ADDR_W + 1 > 14) begin : gen_invalid_status
            initial $fatal(1, "evt_log: count passt nicht in status_word[14:0] (DEPTH=%0d)", DEPTH);
        end
    endgenerate

    localparam [ADDR_W-1:0] LAST_IDX  = DEPTH - 1;
    localparam [ADDR_W-1:0] ADDR_ONE  = {{(ADDR_W-1){1'b0}}, 1'b1};
    localparam [ADDR_W-1:0] ADDR_ZERO = {ADDR_W{1'b0}};
    localparam [ADDR_W:0]   CNT_ONE   = {{(ADDR_W){1'b0}}, 1'b1};
    localparam [ADDR_W:0]   CNT_ZERO  = {(ADDR_W+1){1'b0}};
    localparam [ADDR_W:0]   DEPTH_C   = DEPTH;
    localparam [DROP_W-1:0] DROP_ZERO = {DROP_W{1'b0}};
    localparam [DROP_W-1:0] DROP_ONE  = {{(DROP_W-1){1'b0}}, 1'b1};
    localparam [DROP_W-1:0] DROP_MAX  = {DROP_W{1'b1}};

    reg [TS_W-1:0]   tick_cnt;
    reg [TS_W-1:0]   mem_ts   [0:DEPTH-1];
    reg [DATA_W-1:0] mem_data [0:DEPTH-1];
    reg [ADDR_W-1:0] wr_ptr;
    reg [ADDR_W-1:0] rd_ptr;
    reg [ADDR_W:0]   occ;

    assign time_now  = tick_cnt;

    wire [15:0] drop16;
    generate
        if (DROP_W > 16) begin : gen_drop_sat
            assign drop16 = (|dropped_cnt[DROP_W-1:16]) ? 16'hFFFF : dropped_cnt[15:0];
        end else if (DROP_W == 16) begin : gen_drop_eq
            assign drop16 = dropped_cnt;
        end else begin : gen_drop_ext
            assign drop16 = {{(16-DROP_W){1'b0}}, dropped_cnt};
        end
    endgenerate
    assign status_word = {drop16, overflow, {(15-(ADDR_W+1)){1'b0}}, occ};
    assign count     = occ;
    assign head_ts   = (occ != CNT_ZERO) ? mem_ts[rd_ptr]   : {TS_W{1'b0}};
    assign head_data = (occ != CNT_ZERO) ? mem_data[rd_ptr] : {DATA_W{1'b0}};

    wire do_pop    = pop_en && (occ != CNT_ZERO) && !clr_log;
    wire do_wr     = wr_en && !clr_log;
    wire do_mem_wr = do_wr && ((occ < DEPTH_C) || do_pop);

    // Eigener Taktblock ohne Reset fuer LUTRAM-Erkennung in Vivado
    always @(posedge clk) begin
        if (rst_n && do_mem_wr) begin
            mem_ts[wr_ptr]   <= tick_cnt;
            mem_data[wr_ptr] <= wr_data;
        end
    end

    generate
        if (ASYNC_RST != 0) begin : gen_async_rst
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    tick_cnt    <= {TS_W{1'b0}};
                    wr_ptr      <= ADDR_ZERO;
                    rd_ptr      <= ADDR_ZERO;
                    occ         <= CNT_ZERO;
                    overflow    <= 1'b0;
                    dropped_cnt <= DROP_ZERO;
                end else begin
                    tick_cnt <= tick_cnt + {{(TS_W-1){1'b0}}, 1'b1};
                    if (clr_log) begin
                        wr_ptr <= ADDR_ZERO; rd_ptr <= ADDR_ZERO; occ <= CNT_ZERO;
                        overflow <= 1'b0; dropped_cnt <= DROP_ZERO;
                    end else begin
                        case ({do_wr, do_pop})
                            2'b10: begin
                                if (occ < DEPTH_C) begin
                                    wr_ptr <= (wr_ptr == LAST_IDX) ? ADDR_ZERO : (wr_ptr + ADDR_ONE);
                                    occ    <= occ + CNT_ONE;
                                end else begin
                                    overflow <= 1'b1;
                                    if (dropped_cnt != DROP_MAX) dropped_cnt <= dropped_cnt + DROP_ONE;
                                end
                            end
                            2'b01: begin
                                rd_ptr <= (rd_ptr == LAST_IDX) ? ADDR_ZERO : (rd_ptr + ADDR_ONE);
                                occ    <= occ - CNT_ONE;
                            end
                            2'b11: begin
                                wr_ptr <= (wr_ptr == LAST_IDX) ? ADDR_ZERO : (wr_ptr + ADDR_ONE);
                                rd_ptr <= (rd_ptr == LAST_IDX) ? ADDR_ZERO : (rd_ptr + ADDR_ONE);
                            end
                            default: ;
                        endcase
                    end
                end
            end
        end else begin : gen_sync_rst
            always @(posedge clk) begin
                if (!rst_n) begin
                    tick_cnt    <= {TS_W{1'b0}};
                    wr_ptr      <= ADDR_ZERO;
                    rd_ptr      <= ADDR_ZERO;
                    occ         <= CNT_ZERO;
                    overflow    <= 1'b0;
                    dropped_cnt <= DROP_ZERO;
                end else begin
                    tick_cnt <= tick_cnt + {{(TS_W-1){1'b0}}, 1'b1};
                    if (clr_log) begin
                        wr_ptr <= ADDR_ZERO; rd_ptr <= ADDR_ZERO; occ <= CNT_ZERO;
                        overflow <= 1'b0; dropped_cnt <= DROP_ZERO;
                    end else begin
                        case ({do_wr, do_pop})
                            2'b10: begin
                                if (occ < DEPTH_C) begin
                                    wr_ptr <= (wr_ptr == LAST_IDX) ? ADDR_ZERO : (wr_ptr + ADDR_ONE);
                                    occ    <= occ + CNT_ONE;
                                end else begin
                                    overflow <= 1'b1;
                                    if (dropped_cnt != DROP_MAX) dropped_cnt <= dropped_cnt + DROP_ONE;
                                end
                            end
                            2'b01: begin
                                rd_ptr <= (rd_ptr == LAST_IDX) ? ADDR_ZERO : (rd_ptr + ADDR_ONE);
                                occ    <= occ - CNT_ONE;
                            end
                            2'b11: begin
                                wr_ptr <= (wr_ptr == LAST_IDX) ? ADDR_ZERO : (wr_ptr + ADDR_ONE);
                                rd_ptr <= (rd_ptr == LAST_IDX) ? ADDR_ZERO : (rd_ptr + ADDR_ONE);
                            end
                            default: ;
                        endcase
                    end
                end
            end
        end
    endgenerate
endmodule
