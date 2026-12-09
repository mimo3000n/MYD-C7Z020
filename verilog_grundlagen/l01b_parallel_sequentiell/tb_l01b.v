// tb_l01b.v - legt x an, gibt Takt-Flanken, vergleicht A/B/C/D
module tb_l01b;
    reg        clk, s;
    reg  [3:0] x;
    wire [3:0] za, zb, zc, zd;
    var_a a (.x(x), .s(s), .z(za));
    var_b b (.x(x), .s(s), .z(zb));
    var_c c (.x(x), .s(s), .z(zc));
    var_d d (.clk(clk), .x(x), .s(s), .z(zd));
    task show;
        input [79:0] was;
        $display("%-10s x=%b  A=%b  B=%b  C=%b  D=%b", was, x, za, zb, zc, zd);
    endtask
    task flanke;   // eine steigende Taktflanke
        begin clk = 1'b1; #1; clk = 1'b0; #1; end
    endtask
    initial begin
        clk = 1'b0; s = 1'b1;
        x = 4'b0101; #1; show("x neu");
        flanke;          show("Flanke 1");
        flanke;          show("Flanke 2");
        x = 4'b1001; #1; show("x neu");
        flanke;          show("Flanke 3");
        flanke;          show("Flanke 4");
        $finish;
    end
endmodule
