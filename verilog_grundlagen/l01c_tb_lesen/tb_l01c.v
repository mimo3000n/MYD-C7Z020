// tb_l01c.v - Uebung: erst den initial-Block lesen, dann vorhersagen
module tb_l01c;
    reg        clk, s;
    reg  [3:0] a, b;
    wire [3:0] m, q;
    l01c dut (.clk(clk), .s(s), .a(a), .b(b), .m(m), .q(q));
    task show;
        input [79:0] was;
        $display("%-9s s=%b a=%b b=%b   m=%b  q=%b", was, s, a, b, m, q);
    endtask
    task flanke;
        begin clk = 1'b1; #1; clk = 1'b0; #1; end
    endtask
    initial begin
        clk = 1'b0;
        a = 4'b1100;              #1; show("1 Start");
        s = 1'b0;                 #1; show("2 s");
        b = 4'b1010;              #1; show("3 b");
        flanke;                       show("4 Flanke");
        s = 1'b1;                 #1; show("5 s");
        a = 4'b0001;              #1; show("6 a");
        flanke;                       show("7 Flanke");
        s = 1'bx; b = 4'b0001;    #1; show("8 s,b");
        flanke;                       show("9 Flanke");
        $finish;
    end
endmodule
