`timescale 1ns / 1ps
// tb_axi_ttl_7474.v - Registerkarte ueber AXI4-Lite
module tb_axi_ttl_7474;
    localparam integer AW = 7;
    reg aclk = 0, aresetn = 0;
    reg  [AW-1:0] awaddr = 0, araddr = 0;
    reg  [31:0]   wdata = 0;
    reg  [3:0]    wstrb = 4'hF;
    reg  awvalid = 0, wvalid = 0, bready = 0, arvalid = 0, rready = 0;
    wire awready, wready, bvalid, arready, rvalid;
    wire [1:0] bresp, rresp;
    wire [31:0] rdata;
    reg  [31:0] v, v2;
    integer pass_cnt = 0, fail_cnt = 0, i, guard;

    axi_ttl_7474 #(.C_S_AXI_ADDR_WIDTH(AW), .SIM_MODE(1)) dut (
        .S_AXI_ACLK(aclk), .S_AXI_ARESETN(aresetn),
        .S_AXI_AWADDR(awaddr), .S_AXI_AWPROT(3'd0), .S_AXI_AWVALID(awvalid), .S_AXI_AWREADY(awready),
        .S_AXI_WDATA(wdata), .S_AXI_WSTRB(wstrb), .S_AXI_WVALID(wvalid), .S_AXI_WREADY(wready),
        .S_AXI_BRESP(bresp), .S_AXI_BVALID(bvalid), .S_AXI_BREADY(bready),
        .S_AXI_ARADDR(araddr), .S_AXI_ARPROT(3'd0), .S_AXI_ARVALID(arvalid), .S_AXI_ARREADY(arready),
        .S_AXI_RDATA(rdata), .S_AXI_RRESP(rresp), .S_AXI_RVALID(rvalid), .S_AXI_RREADY(rready));

    always #5 aclk = ~aclk;

    task chk(input cond, input [8*72-1:0] msg);
        begin
            if (cond) pass_cnt = pass_cnt + 1;
            else begin fail_cnt = fail_cnt + 1; $display("FAIL @%0t: %0s", $time, msg); end
        end
    endtask
    task t(input integer n);
        integer j;
        begin for (j = 0; j < n; j = j + 1) begin @(posedge aclk); #1; end end
    endtask
    task wr(input [AW-1:0] a, input [31:0] d, input [3:0] s);
        begin
            @(posedge aclk); awaddr <= a; wdata <= d; wstrb <= s;
            awvalid <= 1; wvalid <= 1; bready <= 1;
            guard = 0; while (!(awready && wready) && guard < 20) begin t(1); guard = guard + 1; end
            t(1); awvalid <= 0; wvalid <= 0;
            guard = 0; while (!bvalid && guard < 20) begin t(1); guard = guard + 1; end
            if (!(bvalid && bresp == 2'b00)) begin fail_cnt = fail_cnt + 1; $display("FAIL: B-Kanal %h", a); end
            t(1); bready <= 0;
        end
    endtask
    task rd(input [AW-1:0] a, output [31:0] d);
        begin
            @(posedge aclk); araddr <= a; arvalid <= 1; rready <= 1;
            guard = 0; while (!arready && guard < 20) begin t(1); guard = guard + 1; end
            t(1); arvalid <= 0;
            guard = 0; while (!rvalid && guard < 20) begin t(1); guard = guard + 1; end
            d = rdata;
            if (!(rvalid && rresp == 2'b00)) begin fail_cnt = fail_cnt + 1; $display("FAIL: R-Kanal %h", a); end
            t(1); rready <= 0;
        end
    endtask
    task stim(input [31:0] w);
        begin
            wr(6'h34, w, 4'hF); t(3);
            guard = 0; v = 2; while (v[1] && guard < 50) begin rd(6'h38, v); guard = guard + 1; end
        end
    endtask

    initial begin
        t(4); aresetn = 1; t(4);
        rd(6'h18, v); chk(v == `TTL_7474_HW_VERSION && v[31:24] == 8'h19, "X1: VERSION = 0x19......");
        rd(6'h00, v); rd(6'h04, v2);
        chk(v == 32'h40 && v2 == 32'hCC, "X2: Reset: CTRL gate_run=1, PINS PRE/CLR=1");
        rd(6'h08, v); chk(v[15:0] == 16'h000A, "X2: Statuswort nach Reset 0x000A");

        wr(6'h04, 32'hCD, 4'hF); t(5); wr(6'h04, 32'hCF, 4'hF); t(10);
        rd(6'h08, v); rd(6'h0C, v2);
        chk(v[0] && v[4] && v2[4] && v2[16] && v2[25:24] == 2'b11, "X3: D1, dann CP1 einzeln: Q1=1, GATES stimmt");
        rd(6'h3C, v); chk(v[15:0] == 16'd3, "X3: SETTLE letzte Unruhe 3 Schritte");
        wr(6'h04, 32'hCC, 4'hF); t(10);
        wr(6'h04, 32'hCF, 4'hF); t(300);
        rd(6'h0C, v); rd(6'h08, v2);
        chk(v[31] && !v[16] && v2[8] && v2[6], "X4: D1+CP1 in einem Schreibzugriff: Gatter schwingt");
        wr(6'h04, 32'hCC, 4'hF); wr(6'h00, 32'h140, 4'hF); t(20);
        rd(6'h0C, v); rd(6'h08, v2);
        chk(!v[31] && v[16] && v2[15:0] == 16'h000A, "X5: soft_reset (CLR): Ruhe, Flags geloescht");

        wr(6'h00, 32'h44, 4'hF); wr(6'h04, 32'hCD, 4'hF); t(5);
        wr(6'h00, 32'h444, 4'hF); t(20); rd(6'h08, v);
        chk(v[0] && !v[2] && v[14], "X6: Kette + step_clk: Q1=1, Q2=0");
        wr(6'h00, 32'h444, 4'hF); t(20); rd(6'h08, v);
        chk(v[0] && v[2] && v[5], "X6: 2. step_clk: Q2=1");

        wr(6'h00, 32'h40, 4'hF); wr(6'h04, 32'hCC, 4'hF); t(10);
        wr(6'h00, 32'h00, 4'hF); rd(6'h0C, v); wr(6'h04, 32'hCE, 4'hF); t(10); rd(6'h0C, v2);
        chk(v2[5:0] == v[5:0] && !v2[16], "X7: gate_run=0: CP1 steht an, Gatter unveraendert");
        for (i = 0; i < 3; i = i + 1) wr(6'h00, 32'h800, 4'hF);
        t(3); rd(6'h0C, v);
        chk(v[16] && !v[4] && v[5], "X7: 3 x gate_step: Ruhe, Q1=0");
        wr(6'h00, 32'h140, 4'hF); wr(6'h04, 32'hCC, 4'hF); t(20);

        stim(32'h3FF); chk(v[0] && v[4] && v[5] && !v[6] && v[15:8] == 8'hFF, "X8: STIM -1, D=1: beide Modelle 1");
        stim(32'h300); chk(v[0] && v[4] && v[6] && v[31:16] > 16'd60, "X8: STIM 0, D=1: Gatter schwingt");
        wr(6'h00, 32'h140, 4'hF); t(20);
        stim(32'h3FD); wr(6'h00, 32'h240, 4'hF); stim(32'h200);
        chk(v[5] && !v[4] && !v[6], "X9: STIM 0, D=0: Gatter alt, Verhalten neu");
        rd(6'h14, v); rd(6'h08, v2); chk(v == 32'd1 && v2[11], "X9: MISM_CNT=1, mism_flag");
        wr(6'h04, 32'h02CC, 4'h2); rd(6'h04, v);
        chk(v == 32'h02CC, "X10: PINS nur Byte 1 (setup=2), Byte 0 bleibt");
        stim(32'h3FD); stim(32'h200); rd(6'h10, v2);
        chk(v[2] && v[5] && v[4] && v2 > 0, "X10: Setup-Fenster 2: Verletzung, Policy haelt Q");
        rd(6'h34, v); chk(v[9:0] == 10'h000, "X10: STIM liest offset/D, arm liest 0");

        wr(6'h00, 32'h340, 4'hF); wr(6'h04, 32'hCC, 4'hF); t(20);
        rd(6'h10, v); rd(6'h14, v2); chk(v == 0 && v2 == 0, "X11: clear_cnt loescht VIOL/MISM");
        wr(6'h2C, 32'h2, 4'hF); t(3);
        wr(6'h04, 32'hC8, 4'hF); t(10); wr(6'h04, 32'hCC, 4'hF); t(10);
        rd(6'h20, v); chk(v[6:0] >= 7'd1 && !v[15], "X12: PRE1 erzeugt Events");
        rd(6'h28, v2); chk(v2[4] && !v2[0] && v2[6], "X12: 1. Event: Verhalten Q1=1, Gatter noch unruhig");
        wr(6'h2C, 32'h1, 4'hF); t(3); rd(6'h20, v2);
        chk(v2[6:0] == v[6:0] - 7'd1, "X12: POP entfernt einen Eintrag");
        for (i = 0; i < 40; i = i + 1) begin
            wr(6'h04, 32'hC8, 4'hF); t(4); wr(6'h04, 32'hCC, 4'hF); t(4);
            wr(6'h04, 32'hC4, 4'hF); t(4); wr(6'h04, 32'hCC, 4'hF); t(4);
        end
        rd(6'h20, v);
        chk(v[6:0] == 7'd64 && v[15] && v[31:16] > 0, "X13: Ueberlauf: count 64, Bit 15, dropped > 0");
        wr(6'h2C, 32'h2, 4'hF); t(3); rd(6'h20, v);
        chk(v == 32'd0, "X13: clr_log setzt EVT_STATUS zurueck");

        // X14: Gatterlaufzeit und Traegheit (ab 0x1902)
        wr(6'h00, 32'h40C0, 4'hF); t(2); rd(6'h00, v);
        chk(v == 32'h40C0, "X14: CTRL [15:12] gate_dly=4, [7] gate_inert=1 zurueckgelesen");
        wr(6'h00, 32'h0040, 4'h1); t(2); rd(6'h00, v);
        chk(v == 32'h4040, "X14: Schreiben nur Byte 0 laesst gate_dly stehen");
        wr(6'h00, 32'h4140, 4'hF); t(60);
        stim(32'h3FC); chk(v[0] && v[5] && !v[6], "X15: Laufzeit 4, Transport: STIM -4, D=1: neu");
        stim(32'h3FD); chk(v[0] && v[6], "X15: STIM -3, D=1: Gatter schwingt");
        wr(6'h00, 32'h41C0, 4'hF); t(60);
        stim(32'h3FD); chk(v[0] && v[5] && !v[6], "X15: Traegheit: STIM -3, D=1: neu, kein Schwingen");
        wr(6'h00, 32'h0140, 4'hF); t(40); rd(6'h00, v);
        chk(v == 32'h40, "X15: zurueck auf Laufzeit 0 (=1), Transport");

        // X16/X17: Laufzeit je Gatter und Flanke, GDLY 0x40 (ab 0x1903)
        rd(7'h40, v); chk(v == 32'd0, "X16: GDLY nach Reset 0");
        wr(7'h40, 32'h80A5_0F3C, 4'hF); t(2); rd(7'h40, v);
        chk(v == 32'h80A5_0F3C, "X16: GDLY [31] und [23:0] zurueckgelesen");
        wr(7'h40, 32'h0000_0000, 4'h8); t(2); rd(7'h40, v);
        chk(v == 32'h00A5_0F3C, "X16: nur Byte 3 schreibt nur das Freigabebit");
        rd(7'h44, v); chk(v == 32'd0, "X16: unbelegte Adresse 0x44 liest 0");
        wr(7'h40, 32'h8002_0000, 4'hF); wr(6'h00, 32'h0140, 4'hF); t(60);
        stim(32'h2FC); stim(32'h3FC);
        chk(v[0] && v[5] && !v[6], "X17: G5 steigend 3: STIM -4, D=1: neu, kein Schwingen");
        // X18: Unruhe-Profil des letzten Stimulus (ab 0x1904)
        rd(7'h44, v); chk(v == {2'd0, 5'd1, 5'd1, 5'd1, 5'd0, 5'd1, 5'd1}, "X18: PROF_TG: je 1 Wechsel G1 G2 G4 G5 G6");
        rd(7'h48, v); chk(v == {7'd0, 9'd10, 7'd0, 9'd6}, "X18: PROF_T: Eingangslatch bei 6, Ausgangslatch (G5 steigend 3) bei 10");
        rd(7'h4C, v); chk(v == 32'd4, "X18: PROF_LO: 4 unruhige Schritte mit G2 = 0");
        wr(7'h40, 32'h0, 4'hF); wr(6'h00, 32'h0140, 4'hF); t(40);

        $display("Summary: %0d/%0d passed (failed=%0d)", pass_cnt, pass_cnt + fail_cnt, fail_cnt);
        if (fail_cnt != 0) $fatal(1, "AXI simulation failed");
        $finish;
    end
endmodule
