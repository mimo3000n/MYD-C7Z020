`timescale 1ns / 1ps
// tb_mux.v - Lernkern 22: alle 64 Kombinationen (d, sel) gegen ein Referenzmodell,
// danach eine X-Tabelle: Was liefert jede Schreibweise bei unbekanntem sel?
module tb_mux;
    reg  [15:0] x;
    reg  [7:0]  cfg;
    wire [15:0] y;
    wire        err;
    wire [31:0] aux;
    wire [6:0]  la;
    integer     n, dd, ss, r4, r2, pass_cnt = 0, fail_cnt = 0;

    mux_core dut (.clk(1'b0), .rst_n(1'b1), .tick(1'b0), .x(x), .cfg(cfg),
                  .y(y), .err(err), .aux(aux), .la(la));

    task check;
        input ok;
        input [511:0] msg;
        begin
            if (ok) pass_cnt = pass_cnt + 1;
            else begin
                fail_cnt = fail_cnt + 1;
                if (fail_cnt <= 10) $display("FAIL d=%b sel=%b: %0s", x[3:0], x[5:4], msg);
            end
        end
    endtask

    task xrow;   // eine Zeile der X-Tabelle
        input [3:0] dv;
        input [1:0] sv;
        begin
            x = {10'd0, sv, dv}; #1;
            $display("  d=%b sel=%b | mux2=%b  tern=%b  case=%b  idx=%b  gate=%b | err=%b",
                     dv, sv, y[0], y[3], y[4], y[5], y[6], err);
        end
    endtask

    initial begin
        cfg = 8'd0;
        // Teil 1: erschoepfend. Referenz rein arithmetisch: Bit ss von dd
        for (n = 0; n < 64; n = n + 1) begin
            dd = n % 16;
            ss = n / 16;
            x  = {10'd0, ss[1:0], dd[3:0]};
            #1;
            r4 = (dd >> ss) & 1;             // mux4: d[sel]
            r2 = (dd >> (ss % 2)) & 1;       // mux2: sel[0] waehlt d0/d1
            check(y[0] === r2[0], "mux2");
            check(y[3] === r4[0], "mux4_tern");
            check(y[4] === r4[0], "mux4_case");
            check(y[5] === r4[0], "mux4_idx");
            check(y[6] === r4[0], "mux4_gate");
            check(err === 1'b0, "err = 0 (alle mux4 einig)");
            check(y[15:7] === 9'd0 && y[2:1] === 2'b00 && aux === 32'd0, "unbenutzte Bits 0");
            check(la === {y[6:3], y[0], ss[1:0]}, "la-Belegung");
        end
        $display("Summary: %0d/%0d passed (failed=%0d)", pass_cnt, pass_cnt + fail_cnt, fail_cnt);

        // Teil 2: X-Tabelle (nur Ausgabe, keine Pruefung)
        $display("X-Tabelle:");
        xrow(4'b1111, 2'bxx);
        xrow(4'b0000, 2'bxx);
        xrow(4'b0110, 2'bxx);
        xrow(4'b1100, 2'b1x);
        xrow(4'b0100, 2'b1x);
        xrow(4'b0011, 2'bx0);

        if (fail_cnt != 0) $fatal(1, "tb_mux: %0d Fehler", fail_cnt);
        $finish;
    end
endmodule
