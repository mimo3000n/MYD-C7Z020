`timescale 1ns / 1ps

module evt_detect (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [14:0] status_15,
    input  wire [15:0] event_seq,
    output wire        wr_en,
    output wire [31:0] wr_data
);
    // Ueberwachte Bits aus status_15 ohne q_prev [2] und changed [5]
    reg  [5:0]  in_d;
    wire [14:0] aligned_15 = {in_d, status_15[8:0]};
    wire [12:0] mon_curr   = {aligned_15[14:6], aligned_15[4:3], aligned_15[1:0]};

    reg [12:0] mon_prev;
    reg        armed;

    assign wr_en   = armed && (mon_curr != mon_prev);
    assign wr_data = {event_seq, 1'b0, aligned_15};

    always @(posedge clk) begin
        if (!rst_n) begin
            in_d     <= 6'd0;
            mon_prev <= 13'd0;
            armed    <= 1'b0;
        end else begin
            in_d     <= status_15[14:9];
            mon_prev <= mon_curr;
            armed    <= 1'b1;
        end
    end
endmodule
