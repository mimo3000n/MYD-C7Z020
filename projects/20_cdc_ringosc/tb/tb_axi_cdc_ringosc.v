`timescale 1ns / 1ps

module tb_axi_cdc_ringosc;
    localparam integer ADDR_W = 7;
    localparam integer DATA_W = 32;

    reg                 aclk;
    reg                 aresetn;
    reg  [ADDR_W-1:0]   awaddr;
    reg  [2:0]          awprot;
    reg                 awvalid;
    wire                awready;
    reg  [DATA_W-1:0]   wdata;
    reg  [(DATA_W/8)-1:0] wstrb;
    reg                 wvalid;
    wire                wready;
    wire [1:0]          bresp;
    wire                bvalid;
    reg                 bready;
    reg  [ADDR_W-1:0]   araddr;
    reg  [2:0]          arprot;
    reg                 arvalid;
    wire                arready;
    wire [DATA_W-1:0]   rdata;
    wire [1:0]          rresp;
    wire                rvalid;
    reg                 rready;

    reg  [31:0]         rd_val;
    reg  [31:0]         v1, v2;
    integer             i;
    integer             n_edges, n_on;
    reg                 prev_b;
    integer             pass_cnt = 0;
    integer             fail_cnt = 0;

    axi_cdc_ringosc #(
        .C_S_AXI_DATA_WIDTH(DATA_W),
        .C_S_AXI_ADDR_WIDTH(ADDR_W),
        .SIM_MODE(1)
    ) dut (
        .S_AXI_ACLK(aclk),
        .S_AXI_ARESETN(aresetn),
        .S_AXI_AWADDR(awaddr),
        .S_AXI_AWPROT(awprot),
        .S_AXI_AWVALID(awvalid),
        .S_AXI_AWREADY(awready),
        .S_AXI_WDATA(wdata),
        .S_AXI_WSTRB(wstrb),
        .S_AXI_WVALID(wvalid),
        .S_AXI_WREADY(wready),
        .S_AXI_BRESP(bresp),
        .S_AXI_BVALID(bvalid),
        .S_AXI_BREADY(bready),
        .S_AXI_ARADDR(araddr),
        .S_AXI_ARPROT(arprot),
        .S_AXI_ARVALID(arvalid),
        .S_AXI_ARREADY(arready),
        .S_AXI_RDATA(rdata),
        .S_AXI_RRESP(rresp),
        .S_AXI_RVALID(rvalid),
        .S_AXI_RREADY(rready)
    );

    always #5 aclk = ~aclk;

    task check_cond;
        input          cond;
        input [1023:0] msg;
        begin
            if (cond) begin
                pass_cnt = pass_cnt + 1;
            end else begin
                fail_cnt = fail_cnt + 1;
                $display("FAIL @ %0t ns: %0s", $time, msg);
            end
        end
    endtask

    task wait_clks;
        input integer n;
        integer i;
        begin
            for (i = 0; i < n; i = i + 1) begin
                @(posedge aclk);
                #1;
            end
        end
    endtask

    task axi_write;
        input [ADDR_W-1:0] addr;
        input [DATA_W-1:0] data;
        input [3:0]        strb;
        integer            guard;
        begin
            @(posedge aclk);
            awaddr  <= addr;
            awvalid <= 1'b1;
            wdata   <= data;
            wstrb   <= strb;
            wvalid  <= 1'b1;
            bready  <= 1'b1;

            guard = 0;
            while (!(awready && wready) && guard < 20) begin
                @(posedge aclk);
                #1;
                guard = guard + 1;
            end
            @(posedge aclk);
            #1;
            awvalid <= 1'b0;
            wvalid  <= 1'b0;

            guard = 0;
            while (!bvalid && guard < 20) begin
                @(posedge aclk);
                #1;
                guard = guard + 1;
            end
            check_cond(bvalid === 1'b1 && bresp === 2'b00, "AXI4-Lite write response OKAY");
            @(posedge aclk);
            #1;
            bready <= 1'b0;
        end
    endtask

    task axi_read;
        input  [ADDR_W-1:0] addr;
        output [DATA_W-1:0] out_data;
        integer             guard;
        begin
            @(posedge aclk);
            araddr  <= addr;
            arvalid <= 1'b1;
            rready  <= 1'b1;

            guard = 0;
            while (!arready && guard < 20) begin
                @(posedge aclk);
                #1;
                guard = guard + 1;
            end
            @(posedge aclk);
            #1;
            arvalid <= 1'b0;

            guard = 0;
            while (!rvalid && guard < 20) begin
                @(posedge aclk);
                #1;
                guard = guard + 1;
            end
            out_data = rdata;
            check_cond(rvalid === 1'b1 && rresp === 2'b00, "AXI4-Lite read response OKAY");
            @(posedge aclk);
            #1;
            rready <= 1'b0;
        end
    endtask

    initial begin
        aclk    = 1'b0;
        aresetn = 1'b0;
        awaddr  = {ADDR_W{1'b0}};
        awprot  = 3'd0;
        awvalid = 1'b0;
        wdata   = {DATA_W{1'b0}};
        wstrb   = 4'hF;
        wvalid  = 1'b0;
        bready  = 1'b0;
        araddr  = {ADDR_W{1'b0}};
        arprot  = 3'd0;
        arvalid = 1'b0;
        rready  = 1'b0;
        rd_val  = 32'd0;

        wait_clks(4);
        aresetn = 1'b1;
        wait_clks(4);

        // R: Register nach Reset, Version, Build-Zeitstempel
        axi_read(6'h18, rd_val);
        check_cond(rd_val[31:24] == 8'h20, "R1: VERSION liefert Projekt-Byte 0x20");
        check_cond(rd_val == `CDC_RINGOSC_HW_VERSION, "R2: VERSION = version.vh");
        axi_read(6'h1C, rd_val);
        check_cond(rd_val == 32'd0, "R3: BUILD_TS ohne USR_ACCESSE2 = 0");
        axi_read(6'h00, rd_val);
        check_cond(rd_val == {16'd0, 1'b0, 1'b0, 4'd4, 1'b0, 2'b00, 5'd10, 1'b0, 1'b0}, "R4: CTRL-Reset k=10, rng_exp=4, alles aus");
        axi_read(6'h04, rd_val);
        check_cond(rd_val == 32'd1000, "R5: WIN-Reset 1000 ms");

        // C: CTRL schreiben und zuruecklesen, k wird auf 23 begrenzt
        axi_write(6'h00, 32'h0000_8000 | (4'd6 << 10) | (1 << 9) | (5'd31 << 2) | 3, 4'hF);
        axi_read(6'h00, rd_val);
        check_cond(rd_val[0] && rd_val[1] && rd_val[6:2] == 5'd23, "C1: ro_en, one_ff, k auf 23 begrenzt");
        check_cond(rd_val[9] && rd_val[13:10] == 4'd6 && rd_val[15], "C2: rng_en, rng_exp, log_lvl");
        check_cond(rd_val[7] == 1'b0 && rd_val[8] == 1'b0 && rd_val[14] == 1'b0, "C3: W1P-Bits lesen 0");
        axi_write(6'h04, 32'd20, 4'b0001);
        axi_read(6'h04, rd_val);
        check_cond(rd_val == 32'h0314, "C4: WIN byteweise: unteres Byte 0x14, oberes bleibt 0x03");
        axi_write(6'h04, 32'd20, 4'hF);
        axi_read(6'h04, rd_val);
        check_cond(rd_val == 32'd20, "C5: WIN = 20 ms");

        // F: Frequenz, Fenster, RNG ueber AXI
        axi_write(6'h00, (4'd4 << 10) | (1 << 9) | (5'd3 << 2) | 1, 4'hF);  // Ring an, k=3, RNG
        wait_clks(4500);
        axi_read(6'h0C, rd_val);
        check_cond(rd_val > 70 && rd_val < 100, "F1: RO_FREQ ~ 86 (Ring / 16 pro 20 us)");
        axi_read(6'h08, rd_val);
        check_cond(rd_val[0] && rd_val[4] && rd_val[6], "F2: STATUS ro_en, freq_valid, rng_en");
        axi_write(6'h00, (4'd4 << 10) | (1 << 9) | (1 << 8) | (5'd3 << 2) | 1, 4'hF); // Fenster 20 ms
        wait_clks(10);
        axi_read(6'h08, rd_val);
        check_cond(rd_val[2], "F3: Fenster laeuft (STATUS[2])");
        wait_clks(2100);
        axi_read(6'h08, rd_val);
        check_cond(!rd_val[2] && rd_val[7], "F4: Fenster fertig (STATUS[7])");
        axi_read(6'h10, v1);
        check_cond(v1 > 150 && v1 < 200, "F5: CDC_CNT ~ 174 Flanken in 20 us");
        axi_read(6'h14, rd_val);
        check_cond(rd_val == 32'd0, "F6: DIS_CNT = 0 ohne Pfadversatz");
        axi_read(6'h3C, v2);
        axi_read(6'h38, rd_val);
        check_cond(v2 > 100 && rd_val > 10 && rd_val < v2, "F7: RNG_RAW und RNG_CNT laufen");

        // L: Event-Log zeichnet Statuswechsel auf
        axi_read(6'h20, rd_val);
        check_cond(rd_val[6:0] >= 7'd3, "L1: Event-Log hat Eintraege (ro_en, Fenster, done)");
        axi_read(6'h28, rd_val);
        check_cond(rd_val[0] == 1'b1, "L2: erster Eintrag: Ring an");

        // G: BTI-Register ab 0x40 (HW 0x2003)
        axi_read(7'h40, rd_val);
        check_cond(rd_val == 32'd0, "G1: CTRL2-Reset 0");
        axi_read(7'h58, rd_val);
        check_cond(rd_val[15:0] == 16'd16 && rd_val[19:16] == 4'd4, "G2: HEAT_INFO 4 Gruppen x 16 FF (Simulation)");
        axi_write(7'h40, 32'h0000_0A37, 4'hF);
        axi_read(7'h40, rd_val);
        check_cond(rd_val == 32'h0000_0A37, "G3: CTRL2 dut_dc, ref_burst, ref_cont, meas_exp=3, heat=0xA");
        axi_read(7'h08, rd_val);
        check_cond(rd_val[8] && rd_val[9] && rd_val[10] && rd_val[11], "G4: STATUS[11:8] dut_dc, ref_burst, ref_cont, heat");
        v1 = dut.u_heat.g_grp[1].sh; wait_clks(1); v2 = dut.u_heat.g_grp[1].sh;
        check_cond(v1[15:0] == ~v2[15:0], "G5: Heizgruppe 1 kippt jedes FF in jedem Takt");
        v1 = dut.u_heat.g_grp[0].sh; wait_clks(3); v2 = dut.u_heat.g_grp[0].sh;
        check_cond(v1 == v2, "G6: Heizgruppe 0 (aus) steht");
        axi_write(7'h40, 32'h0000_0004, 4'hF);   // nur REF dauernd, Messtor jede Torzeit
        wait_clks(4500);
        axi_read(7'h44, rd_val);
        check_cond(rd_val > 70 && rd_val < 100, "G7: REF_FREQ ~ 86 pro 20 us");
        axi_read(7'h50, v1); wait_clks(2100); axi_read(7'h50, v2);
        check_cond(v2 == v1 + 1, "G8: S_SEQ +1 je Torzeit (meas_exp = 0)");
        axi_read(7'h4C, rd_val);
        check_cond(rd_val > 70 && rd_val < 100, "G9: S_REF im Messtor gezaehlt");
        axi_read(7'h54, rd_val);
        check_cond(rd_val >= 5, "G10: GATE_CNT zaehlt Torzeiten");
        axi_write(7'h40, 32'h0000_0000, 4'hF);

        // H: periodisches Heizen (HW 0x2004): CTRL2[15:12] = n, Simulation Periode 2^(n+4) Takte
        axi_write(7'h40, 32'h0000_1304, 4'hF);   // n=1 (32 Takte), Gruppen 0+1, REF dauernd
        axi_read(7'h40, rd_val);
        check_cond(rd_val == 32'h0000_1304, "H1: CTRL2 liest heat_per zurueck");
        n_edges = 0; n_on = 0; prev_b = dut.heat_eff[0];
        for (i = 0; i < 320; i = i + 1) begin
            wait_clks(1);
            if (dut.heat_eff[0] != prev_b) n_edges = n_edges + 1;
            if (dut.heat_eff[0]) n_on = n_on + 1;
            prev_b = dut.heat_eff[0];
        end
        check_cond(n_edges >= 19 && n_edges <= 21, "H2: 20 Flanken in 10 Perioden (32 Takte)");
        check_cond(n_on >= 150 && n_on <= 170, "H3: Tastverhaeltnis 50 %");
        check_cond(dut.heat_eff[2] == 1'b0 && dut.heat_eff[0] == dut.heat_eff[1], "H4: nur freigegebene Gruppen, gemeinsam");
        check_cond(dut.la[6] == (|dut.heat_eff), "H5: J13-6 zeigt die Heizphase");
        axi_read(7'h08, rd_val);
        check_cond(rd_val[11] == 1'b1, "H6: STATUS.heat zeigt die Konfiguration, nicht die Phase");
        axi_write(7'h40, 32'h0000_2104, 4'hF);   // n=2: 64 Takte, Start mit "an"
        wait_clks(3);
        check_cond(dut.heat_eff[0] == 1'b1, "H7: neue Periode beginnt mit an");
        wait_clks(34);
        axi_read(7'h58, rd_val);
        check_cond(rd_val[29] == 1'b0 && dut.heat_eff[0] == 1'b0, "H8: nach halber Periode aus, HEAT_INFO[29] = Phase");
        axi_write(7'h40, 32'h0000_0104, 4'hF);   // heat_per = 0: dauernd
        wait_clks(80);
        check_cond(dut.heat_eff[0] == 1'b1, "H9: heat_per = 0 heizt dauernd");
        axi_write(7'h40, 32'h0000_0000, 4'hF);

        // X: clear und soft_reset
        axi_write(6'h00, (1 << 7) | 1, 4'hF);
        axi_read(6'h10, rd_val);
        check_cond(rd_val == 32'd0, "X1: clear loescht CDC_CNT");
        axi_read(6'h38, rd_val);
        check_cond(rd_val == 32'd0, "X2: clear loescht RNG_CNT");
        axi_write(6'h00, 32'h0000_4000 | 1, 4'hF);
        wait_clks(4);
        axi_read(6'h20, rd_val);
        check_cond(rd_val[6:0] == 7'd0, "X3: soft_reset leert das Event-Log");
        axi_read(6'h0C, rd_val);
        check_cond(rd_val == 32'd0, "X4: soft_reset setzt RO_FREQ zurueck");

        $display("Summary: %0d/%0d passed (failed=%0d)", pass_cnt, pass_cnt + fail_cnt, fail_cnt);
        if (fail_cnt != 0) begin
            $fatal(1, "AXI simulation failed with %0d errors", fail_cnt);
        end
        $finish;
    end
endmodule
