`timescale 1ns / 1ps

module alu_8bit (
    input  wire [7:0] A,
    input  wire [7:0] B,
    input  wire [3:0] op,
    input  wire       cin,
    output reg  [7:0] Y,
    output wire       Z,
    output wire       N,
    output reg        C,
    output reg        V
);
    reg [8:0] tmp;

    always @(*) begin
        Y   = 8'h00;
        C   = 1'b0;
        V   = 1'b0;
        tmp = 9'h000;

        case (op)
            4'b0000: begin tmp = {1'b0, A} + {1'b0, B};               Y = tmp[7:0]; C = tmp[8];  V = (A[7] == B[7]) && (Y[7] != A[7]); end // ADD
            4'b0001: begin tmp = {1'b0, A} + {1'b0, B} + {8'h0, cin}; Y = tmp[7:0]; C = tmp[8];  V = (A[7] == B[7]) && (Y[7] != A[7]); end // ADC
            4'b0010: begin tmp = {1'b0, A} - {1'b0, B};               Y = tmp[7:0]; C = ~tmp[8]; V = (A[7] != B[7]) && (Y[7] != A[7]); end // SUB
            4'b0011: begin tmp = {1'b0, A} - {1'b0, B} - {8'h0,~cin}; Y = tmp[7:0]; C = ~tmp[8]; V = (A[7] != B[7]) && (Y[7] != A[7]); end // SBC
            4'b0100: Y = A & B;                                                                                                             // AND
            4'b0101: Y = A | B;                                                                                                             // OR
            4'b0110: Y = A ^ B;                                                                                                             // XOR
            4'b0111: Y = ~A;                                                                                                                // NOT
            4'b1000: begin C = A[7]; Y = {A[6:0], 1'b0}; end                                                                                // LSL
            4'b1001: begin C = A[0]; Y = {1'b0, A[7:1]}; end                                                                                // LSR
            4'b1010: begin C = A[0]; Y = {A[7], A[7:1]}; end                                                                                // ASR
            4'b1011: begin C = A[7]; Y = {A[6:0], cin};  end                                                                                // ROL
            4'b1100: begin C = A[0]; Y = {cin, A[7:1]};  end                                                                                // ROR
            4'b1101: begin tmp = {1'b0, A} + 9'd1; Y = tmp[7:0]; C = tmp[8];  V = (A == 8'h7F); end                                         // INC
            4'b1110: begin tmp = {1'b0, A} - 9'd1; Y = tmp[7:0]; C = ~tmp[8]; V = (A == 8'h80); end                                         // DEC
            4'b1111: Y = A;                                                                                                                 // PASS
            default: Y = 8'h00;
        endcase
    end

    assign Z = (Y == 8'h00);
    assign N = Y[7];
endmodule
