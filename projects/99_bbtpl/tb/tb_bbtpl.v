`timescale 1ns / 1ps
// tb_bbtpl.v - erschoepfender Test des Platzhalter-Kerns (alle 2^16 x, cfg 0/1)
module tb_bbtpl;
    reg  [15:0] x;
    reg  [7:0]  cfg;
    wire [15:0] y;
    wire        err;
    wire [31:0] aux;
    wire [6:0]  la;
    integer     n, c, pass_cnt = 0, fail_cnt = 0;

    bbtpl_core dut (.clk(1'b0), .rst_n(1'b1), .tick(1'b0), .x(x), .cfg(cfg),
                    .y(y), .err(err), .aux(aux), .la(la));

    task check;
        input ok;
        input [511:0] msg;
        begin
            if (ok) pass_cnt = pass_cnt + 1;
            else begin
                fail_cnt = fail_cnt + 1;
                if (fail_cnt <= 10) $display("FAIL x=%h cfg=%h: %0s", x, cfg, msg);
            end
        end
    endtask

    initial begin
        for (c = 0; c < 2; c = c + 1) begin
            cfg = c[7:0];
            for (n = 0; n < 65536; n = n + 1) begin
                x = n[15:0];
                #1;
`ifdef BUG_DEMO
                check(y === x, "y = x (absichtlich falsche Erwartung)");
`else
                check(y === ~x && err === 1'b0 && aux === 32'd0, "y = ~x, err = 0, aux = 0");
`endif
                check(la[3:0] === x[3:0] && la[6:4] === (c ? ~x[2:0] : x[6:4]), "la-Belegung");
            end
        end
        $display("Summary: %0d/%0d passed (failed=%0d)", pass_cnt, pass_cnt + fail_cnt, fail_cnt);
        if (fail_cnt != 0) $fatal(1, "tb_bbtpl: %0d Fehler", fail_cnt);
        $finish;
    end
endmodule
