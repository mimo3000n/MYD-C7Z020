`timescale 1ns / 1ps

module evt_log (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [14:0] status_15,
    input  wire [15:0] event_seq,
    input  wire        evt_pop,
    input  wire        evt_clear,
    output wire [6:0]  evt_count,
    output reg         evt_overflow,
    output reg  [15:0] evt_dropped,
    output wire [31:0] evt_ts,
    output wire [31:0] evt_data,
    output reg  [31:0] time_now
);
    // Ueberwachte Bits aus status_15 ohne q_prev [2] und changed [5]
    reg  [5:0]  in_d;
    wire [14:0] aligned_15 = {in_d, status_15[8:0]};
    wire [12:0] mon_curr   = {aligned_15[14:6], aligned_15[4:3], aligned_15[1:0]};

    reg [12:0] mon_prev;
    reg        armed;
    reg [63:0] mem [0:63];
    reg [5:0]  wr_ptr;
    reg [5:0]  rd_ptr;
    reg [6:0]  count;

    wire evt_trig = armed && (mon_curr != mon_prev);
    wire do_pop   = evt_pop && (count > 7'd0);
    wire can_push = evt_trig && ((count < 7'd64) || do_pop);
    wire is_drop  = evt_trig && (count == 7'd64) && !do_pop;

    assign evt_count = count;
    assign evt_ts    = (count > 7'd0) ? mem[rd_ptr][31:0]  : 32'd0;
    assign evt_data  = (count > 7'd0) ? mem[rd_ptr][63:32] : 32'd0;

    always @(posedge clk) begin
        if (!rst_n) begin
            time_now     <= 32'd0;
            in_d         <= 6'd0;
            mon_prev     <= 13'd0;
            armed        <= 1'b0;
            wr_ptr       <= 6'd0;
            rd_ptr       <= 6'd0;
            count        <= 7'd0;
            evt_overflow <= 1'b0;
            evt_dropped  <= 16'd0;
        end else begin
            time_now <= time_now + 32'd1;
            in_d     <= status_15[14:9];
            mon_prev <= mon_curr;
            armed    <= 1'b1;

            if (evt_clear) begin
                wr_ptr       <= 6'd0;
                rd_ptr       <= 6'd0;
                count        <= 7'd0;
                evt_overflow <= 1'b0;
                evt_dropped  <= 16'd0;
            end else begin
                if (can_push) begin
                    mem[wr_ptr] <= {event_seq, 1'b0, aligned_15, time_now};
                    wr_ptr      <= wr_ptr + 6'd1;
                end
                if (do_pop) rd_ptr <= rd_ptr + 6'd1;
                if (can_push && !do_pop) count <= count + 7'd1;
                else if (!can_push && do_pop) count <= count - 7'd1;
                if (is_drop) begin
                    evt_overflow <= 1'b1;
                    if (evt_dropped != 16'hFFFF) evt_dropped <= evt_dropped + 16'd1;
                end
            end
        end
    end
endmodule
