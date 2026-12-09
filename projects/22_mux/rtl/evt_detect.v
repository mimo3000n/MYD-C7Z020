`timescale 1ns / 1ps

module evt_detect (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        arm_in,
    input  wire [15:0] status_16,
    input  wire [15:0] event_seq,
    output reg         wr_en,
    output reg  [31:0] wr_data
);

    reg        armed;
    reg [15:0] prev_status;

    always @(posedge clk) begin
        if (!rst_n) begin
            armed       <= 1'b0;
            prev_status <= 16'd0;
            wr_en       <= 1'b0;
            wr_data     <= 32'd0;
        end else begin
            wr_en <= 1'b0;
            if (!arm_in) begin
                armed       <= 1'b0;
                prev_status <= status_16;
            end else if (!armed) begin
                armed       <= 1'b1;
                prev_status <= status_16;
            end else if (status_16 != prev_status) begin
                prev_status <= status_16;
                wr_en       <= 1'b1;
                wr_data     <= {event_seq, status_16};
            end
        end
    end

endmodule
