`timescale 1ns / 1ps
// tb_axi_mux.v - Registerkarte, Auto-Zaehler (PDEP), J13, Events, soft_reset
module tb_axi_mux;
    localparam integer ADDR_W = 6;
    localparam integer DATA_W = 32;

    reg                 aclk, aresetn;
    reg  [ADDR_W-1:0]   awaddr, araddr;
    reg  [2:0]          awprot, arprot;
    reg                 awvalid, wvalid, bready, arvalid, rready;
    reg  [DATA_W-1:0]   wdata;
    reg  [3:0]          wstrb;
    wire                awready, wready, bvalid, arready, rvalid;
    wire [1:0]          bresp, rresp;
    wire [DATA_W-1:0]   rdata;
    wire [7:0]          la;

    reg  [31:0]         rd_val, v0, v1;
    integer             pass_cnt = 0;
    integer             fail_cnt = 0;
    integer             trig_seen;
    integer             k, n_bad, n_sep, n_x;

    axi_mux #(.C_S_AXI_DATA_WIDTH(DATA_W), .C_S_AXI_ADDR_WIDTH(ADDR_W)) dut (
        .S_AXI_ACLK(aclk), .S_AXI_ARESETN(aresetn),
        .S_AXI_AWADDR(awaddr), .S_AXI_AWPROT(awprot), .S_AXI_AWVALID(awvalid), .S_AXI_AWREADY(awready),
        .S_AXI_WDATA(wdata), .S_AXI_WSTRB(wstrb), .S_AXI_WVALID(wvalid), .S_AXI_WREADY(wready),
        .S_AXI_BRESP(bresp), .S_AXI_BVALID(bvalid), .S_AXI_BREADY(bready),
        .S_AXI_ARADDR(araddr), .S_AXI_ARPROT(arprot), .S_AXI_ARVALID(arvalid), .S_AXI_ARREADY(arready),
        .S_AXI_RDATA(rdata), .S_AXI_RRESP(rresp), .S_AXI_RVALID(rvalid), .S_AXI_RREADY(rready),
        .la(la)
    );

    always #5 aclk = ~aclk;
    always @(posedge aclk) if (la[7]) trig_seen = trig_seen + 1;

    // Referenz des Kerns (wie core_model in sw/mux_web.py)
    function [15:0] ref_y;
        input [15:0] xv;
        begin
            ref_y = {9'd0, {4{xv[xv[5:4]]}}, 2'b00, xv[xv[4]]};
        end
    endfunction
    function [6:0] ref_la;
        input [15:0] xv;
        begin
            ref_la = {{4{xv[xv[5:4]]}}, xv[xv[4]], xv[5:4]};
        end
    endfunction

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
        aclk = 1'b0; aresetn = 1'b0; trig_seen = 0;
        awaddr = 0; awprot = 0; awvalid = 0; wdata = 0; wstrb = 4'hF; wvalid = 0; bready = 0;
        araddr = 0; arprot = 0; arvalid = 0; rready = 0;
        wait_clks(5);
        aresetn = 1'b1;
        wait_clks(5);

        // 1. Kennung und Resetwerte
        axi_read(6'h18, rd_val);
        check_cond(rd_val == `MUX_HW_VERSION && rd_val[31:24] == 8'h22, "VERSION = MUX_HW_VERSION, Projekt 22");
        axi_read(6'h1C, rd_val);  check_cond(rd_val == 32'd0, "BUILD_TS = 0 in der Simulation");
        axi_read(6'h00, rd_val);  check_cond(rd_val == 32'd0, "CTRL Resetwert 0");
        axi_read(6'h04, rd_val);  check_cond(rd_val == 32'd0, "INPUTS Resetwert 0");
        axi_read(6'h14, rd_val);  check_cond(rd_val == 32'd0, "LA_CFG Resetwert 0");
        axi_read(6'h08, rd_val);  check_cond(rd_val[15:0] == ref_y(16'h0000), "STATUS y nach Reset (x = 0)");
        axi_read(6'h0C, rd_val);  check_cond(rd_val == 32'd0, "ERR_CNT = 0");

        // 2. AXI-Eingang
        axi_write(6'h04, 32'h0000_A5C3, 4'hF);
        wait_clks(3);
        axi_read(6'h04, rd_val);  check_cond(rd_val == 32'h0000_A5C3, "INPUTS liest zurueck");
        axi_read(6'h10, rd_val);  check_cond(rd_val[15:0] == 16'hA5C3, "APPLIED x = INPUTS");
        axi_read(6'h08, rd_val);  check_cond(rd_val[15:0] == ref_y(16'hA5C3), "STATUS y = Kern(x)");
        axi_write(6'h04, 32'h0000_00FF, 4'h1);   // nur Byte 0
        wait_clks(2);
        axi_read(6'h04, rd_val);  check_cond(rd_val == 32'h0000_A5FF, "INPUTS byteweise (WSTRB)");

        // 3. step + PDEP: mask 0x8001, Zaehler 1 -> x[0], Zaehler 2 -> x[15]
        axi_write(6'h04, 32'h8001_0000, 4'hF);
        axi_write(6'h00, 32'h0000_0080, 4'hF);   // clear_cnt
        axi_write(6'h00, 32'h0000_0100, 4'hF);   // step
        wait_clks(3);
        axi_read(6'h10, rd_val);  check_cond(rd_val == 32'h0001_0001, "step 1: Zaehler 1 -> x[0]");
        axi_write(6'h00, 32'h0000_0100, 4'hF);
        wait_clks(3);
        axi_read(6'h10, rd_val);  check_cond(rd_val == 32'h0002_8000, "step 2: Zaehler 2 -> x[15]");
        axi_read(6'h00, rd_val);  check_cond(rd_val[8] == 1'b0, "W1P step liest 0");
        axi_write(6'h04, 32'h0030_000F, 4'hF);   // mask x[5:4], Rest aus INPUTS
        axi_write(6'h00, 32'h0000_0100, 4'hF);   // Zaehler 3
        wait_clks(3);
        axi_read(6'h10, rd_val);  check_cond(rd_val[15:0] == 16'h003F, "mask 0x0030: Zaehler 3 -> x[5:4] = 11");

        // 4. run: div 0 = jeder Takt, div 3 = alle 8 Takte
        axi_write(6'h00, 32'h0000_0080, 4'hF);
        axi_write(6'h00, 32'h0000_0001, 4'hF);   // run, div 0
        axi_read(6'h38, v0);
        wait_clks(40);
        axi_read(6'h38, v1);
        check_cond(v1 - v0 >= 40 && v1 - v0 <= 50, "run div 0: ein Schritt je Takt");
        axi_write(6'h00, 32'h0000_3001, 4'hF);   // run, div 3
        axi_read(6'h38, v0);
        wait_clks(80);
        axi_read(6'h38, v1);
        check_cond(v1 - v0 >= 10 && v1 - v0 <= 13, "run div 3: ein Schritt je 8 Takte");
        axi_read(6'h00, rd_val);  check_cond(rd_val == 32'h0000_3001, "CTRL liest run/div zurueck");
        axi_write(6'h00, 32'h0001_0000, 4'hF);   // run aus, div 16
        axi_read(6'h38, v0);
        wait_clks(20);
        axi_read(6'h38, v1);
        check_cond(v1 == v0, "run aus: Zaehler steht");
        axi_read(6'h00, rd_val);  check_cond(rd_val == 32'h0001_0000, "CTRL div[4] liest zurueck");
        axi_write(6'h00, 32'h0000_0080, 4'hF);
        wait_clks(2);
        axi_read(6'h38, rd_val);  check_cond(rd_val == 32'd0, "clear_cnt setzt AUTO_CNT auf 0");

        // 5. J13: la[3:0] = x[3:0], la[6:4] je cfg[0], la[7] Trigger bei Aenderung
        axi_write(6'h04, 32'h0000_0075, 4'hF);
        wait_clks(3);
        check_cond(la[6:0] == ref_la(16'h0075), "la[6:0] = {gate,idx,case,tern,mux2,sel}");
        axi_write(6'h14, 32'h0000_005B, 4'hF);
        wait_clks(3);
        axi_read(6'h14, rd_val);  check_cond(rd_val == 32'h0000_005B, "LA_CFG liest zurueck");
        check_cond(la[6:0] == ref_la(16'h0075), "la[6:0] unabhaengig von cfg (Stufe 1)");
        trig_seen = 0;
        axi_write(6'h04, 32'h0000_0076, 4'hF);
        wait_clks(4);
        check_cond(trig_seen == 1 && la[7] == 1'b0, "Trigger: genau 1 Takt je Aenderung");
        axi_read(6'h34, rd_val);  check_cond(rd_val == 32'd0, "AUX = 0 (Platzhalter)");

        // 6. Event-Log: Aenderung von y erzeugt ein Event, bei run nur err
        axi_write(6'h2C, 32'h0000_0002, 4'hF);
        wait_clks(3);
        axi_write(6'h04, 32'h0000_1234, 4'hF);
        wait_clks(4);
        axi_read(6'h20, rd_val);  check_cond(rd_val[14:0] == 15'd1, "Event-Log: 1 Eintrag nach INPUTS");
        axi_read(6'h28, rd_val);  check_cond(rd_val[15:0] == ref_y(16'h1234), "Event-Daten = neues y");
        axi_write(6'h2C, 32'h0000_0001, 4'hF);   // pop
        wait_clks(2);
        axi_read(6'h20, rd_val);  check_cond(rd_val[14:0] == 15'd0, "pop leert den Eintrag");
        axi_write(6'h04, 32'h0003_0000, 4'hF);
        axi_write(6'h00, 32'h0000_0001, 4'hF);   // run, div 0
        wait_clks(50);
        axi_write(6'h00, 32'h0000_0000, 4'hF);
        wait_clks(3);
        axi_read(6'h20, rd_val);  check_cond(rd_val[14:0] <= 15'd3, "run: hoechstens 3 Events, keine Flut");

        // 6b. Schnappschuss SNAP (0x3C): x und y aus einem Wort, waehrend der Zaehler laeuft
        axi_write(6'h04, 32'h003F_0000, 4'hF);   // alle 6 Kern-Eingaenge vom Zaehler
        axi_write(6'h00, 32'h0000_0001, 4'hF);   // run, div 0: x wechselt jeden Takt
        n_bad = 0; n_sep = 0; n_x = 0; v1 = 32'hFFFF_FFFF;
        for (k = 0; k < 20; k = k + 1) begin
            axi_read(6'h3C, rd_val);
            if (rd_val[15:0] !== ref_y(rd_val[31:16])) n_bad = n_bad + 1;
            if (rd_val[31:16] != v1[31:16]) n_x = n_x + 1;
            v1 = rd_val;
            axi_read(6'h08, v0);                 // zum Vergleich: getrennt gelesen
            axi_read(6'h10, rd_val);
            if (v0[15:0] !== ref_y(rd_val[15:0])) n_sep = n_sep + 1;
        end
        axi_write(6'h00, 32'h0000_0000, 4'hF);
        $display("  getrennt gelesen (STATUS, APPLIED): %0d von 20 inkonsistent", n_sep);
        check_cond(n_x >= 10, "SNAP: x aendert sich waehrend run");
        check_cond(n_bad == 0, "SNAP: y passt in jedem Lesezugriff zu x");

        // 7. soft_reset
        axi_write(6'h14, 32'h0000_0001, 4'hF);
        axi_write(6'h00, 32'h0000_0040, 4'hF);
        wait_clks(4);
        axi_read(6'h04, rd_val);  check_cond(rd_val == 32'd0, "soft_reset: INPUTS 0");
        axi_read(6'h14, rd_val);  check_cond(rd_val == 32'd0, "soft_reset: LA_CFG 0");
        axi_read(6'h00, rd_val);  check_cond(rd_val == 32'd0, "soft_reset: CTRL 0, W1P liest 0");
        axi_read(6'h20, rd_val);  check_cond(rd_val[14:0] == 15'd0, "soft_reset: Event-Log leer");

        $display("Summary: %0d/%0d passed (failed=%0d)", pass_cnt, pass_cnt + fail_cnt, fail_cnt);
        if (fail_cnt != 0) $fatal(1, "AXI simulation failed with %0d errors", fail_cnt);
        $finish;
    end
endmodule
