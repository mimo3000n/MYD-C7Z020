// tb_l01.v - legt Werte an, wartet 1 ns, gibt aus
module tb_l01;
    reg  [3:0] x;
    reg        s;
    wire [3:0] y, z, w;
    integer    n;
    l01 dut (.x(x), .s(s), .y(y), .z(z), .w(w));
    initial begin
        s = 1'b0;
        for (n = 0; n < 4; n = n + 1) begin
            x = n; #1;
            $display("s=%b x=%b  y=%b  z=%b  w=%b", s, x, y, z, w);
        end
        s = 1'b1; x = 4'b0011; #1;
        $display("s=%b x=%b  y=%b  z=%b  w=%b", s, x, y, z, w);
        s = 1'bx; x = 4'b0011; #1;
        $display("s=%b x=%b  y=%b  z=%b  w=%b", s, x, y, z, w);
        $finish;
    end
endmodule
