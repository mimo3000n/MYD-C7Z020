`timescale 1ns / 1ps

module evt_log #(
    parameter integer TS_W   = 32,
    parameter integer DATA_W = 24,
    parameter integer DEPTH  = 64,
    parameter integer ADDR_W = $clog2(DEPTH)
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
    output reg  [31:0]         dropped_cnt
);
    reg [TS_W-1:0]   tick_cnt;
    reg [TS_W-1:0]   mem_ts   [0:DEPTH-1];
    reg [DATA_W-1:0] mem_data [0:DEPTH-1];
    reg [ADDR_W-1:0] wr_ptr;
    reg [ADDR_W-1:0] rd_ptr;
    reg [ADDR_W:0]   occ;

    assign time_now  = tick_cnt;
    assign count     = occ;
    assign head_ts   = (occ != 0) ? mem_ts[rd_ptr]   : {TS_W{1'b0}};
    assign head_data = (occ != 0) ? mem_data[rd_ptr] : {DATA_W{1'b0}};

    wire do_pop = pop_en && (occ != 0) && !clr_log;
    wire do_wr  = wr_en && !clr_log;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tick_cnt    <= {TS_W{1'b0}};
            wr_ptr      <= {ADDR_W{1'b0}};
            rd_ptr      <= {ADDR_W{1'b0}};
            occ         <= {(ADDR_W+1){1'b0}};
            overflow    <= 1'b0;
            dropped_cnt <= 32'd0;
        end else begin
            tick_cnt <= tick_cnt + {{(TS_W-1){1'b0}}, 1'b1};

            if (clr_log) begin
                wr_ptr      <= {ADDR_W{1'b0}};
                rd_ptr      <= {ADDR_W{1'b0}};
                occ         <= {(ADDR_W+1){1'b0}};
                overflow    <= 1'b0;
                dropped_cnt <= 32'd0;
            end else begin
                case ({do_wr, do_pop})
                    2'b10: begin
                        if (occ < DEPTH[ADDR_W:0]) begin
                            mem_ts[wr_ptr]   <= tick_cnt;
                            mem_data[wr_ptr] <= wr_data;
                            wr_ptr           <= wr_ptr + {{(ADDR_W-1){1'b0}}, 1'b1};
                            occ              <= occ + {{(ADDR_W){1'b0}}, 1'b1};
                        end else begin
                            overflow    <= 1'b1;
                            dropped_cnt <= dropped_cnt + 32'd1;
                        end
                    end
                    2'b01: begin
                        rd_ptr <= rd_ptr + {{(ADDR_W-1){1'b0}}, 1'b1};
                        occ    <= occ - {{(ADDR_W){1'b0}}, 1'b1};
                    end
                    2'b11: begin
                        mem_ts[wr_ptr]   <= tick_cnt;
                        mem_data[wr_ptr] <= wr_data;
                        wr_ptr           <= wr_ptr + {{(ADDR_W-1){1'b0}}, 1'b1};
                        rd_ptr           <= rd_ptr + {{(ADDR_W-1){1'b0}}, 1'b1};
                    end
                    default: ;
                endcase
            end
        end
    end
endmodule
