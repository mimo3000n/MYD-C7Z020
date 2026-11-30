`timescale 1ns / 1ps
`include "version.vh"

module tb_sr_latch;

    localparam [5:0] REG_CTRL        = 6'h00;
    localparam [5:0] REG_INPUTS      = 6'h04;
    localparam [5:0] REG_STATUS      = 6'h08;
    localparam [5:0] REG_CHANGE_CNT  = 6'h0C;
    localparam [5:0] REG_INVALID_CNT = 6'h10;
    localparam [5:0] REG_RACE_CNT    = 6'h14;
    localparam [5:0] REG_VERSION     = 6'h18;

    localparam [2:0] OP_INIT    = 3'd0;
    localparam [2:0] OP_HOLD    = 3'd1;
    localparam [2:0] OP_SET     = 3'd2;
    localparam [2:0] OP_RESET   = 3'd3;
    localparam [2:0] OP_INVALID = 3'd4;
    localparam [2:0] OP_RACE    = 3'd5;
    localparam [2:0] OP_LOCKED  = 3'd6;

    reg         aclk    = 1'b0;
    reg         aresetn = 1'b0;

    reg  [5:0]  awaddr  = 6'd0;
    reg         awvalid = 1'b0;
    wire        awready;
    reg  [31:0] wdata   = 32'd0;
    reg  [3:0]  wstrb   = 4'hF;
    reg         wvalid  = 1'b0;
    wire        wready;
    wire [1:0]  bresp;
    wire        bvalid;
    reg         bready  = 1'b0;

    reg  [5:0]  araddr  = 6'd0;
    reg         arvalid = 1'b0;
    wire        arready;
    wire [31:0] rdata;
    wire [1:0]  rresp;
    wire        rvalid;
    reg         rready  = 1'b0;

    always #5 aclk = ~aclk; // 100 MHz

    axi_sr_latch #(
        .C_S_AXI_DATA_WIDTH (32),
        .C_S_AXI_ADDR_WIDTH (6),
        .SIM_MODE           (1)
    ) dut (
        .S_AXI_ACLK    (aclk),
        .S_AXI_ARESETN (aresetn),
        .S_AXI_AWADDR  (awaddr),
        .S_AXI_AWPROT  (3'b000),
        .S_AXI_AWVALID (awvalid),
        .S_AXI_AWREADY (awready),
        .S_AXI_WDATA   (wdata),
        .S_AXI_WSTRB   (wstrb),
        .S_AXI_WVALID  (wvalid),
        .S_AXI_WREADY  (wready),
        .S_AXI_BRESP   (bresp),
        .S_AXI_BVALID  (bvalid),
        .S_AXI_BREADY  (bready),
        .S_AXI_ARADDR  (araddr),
        .S_AXI_ARPROT  (3'b000),
        .S_AXI_ARVALID (arvalid),
        .S_AXI_ARREADY (arready),
        .S_AXI_RDATA   (rdata),
        .S_AXI_RRESP   (rresp),
        .S_AXI_RVALID  (rvalid),
        .S_AXI_RREADY  (rready)
    );

    integer pass_cnt = 0;
    integer fail_cnt = 0;
    reg [31:0] rd, t0, t1, t2, d1, d2;
    reg [31:0] cnt_before;
    integer    k;
    integer    saw_bounce_low;
    integer    q_dropped;

    task axi_write(input [5:0] addr, input [31:0] data);
        begin
            @(posedge aclk);
            awaddr  <= addr;
            awvalid <= 1'b1;
            wdata   <= data;
            wstrb   <= 4'hF;
            wvalid  <= 1'b1;
            bready  <= 1'b1;
            wait (awready && wready);
            @(posedge aclk);
            awvalid <= 1'b0;
            wvalid  <= 1'b0;
            wait (bvalid);
            @(posedge aclk);
            bready  <= 1'b0;
        end
    endtask

    task axi_read(input [5:0] addr, output [31:0] data);
        begin
            @(posedge aclk);
            araddr  <= addr;
            arvalid <= 1'b1;
            rready  <= 1'b1;
            wait (arready);
            @(posedge aclk);
            arvalid <= 1'b0;
            wait (rvalid);
            data = rdata;
            @(posedge aclk);
            rready  <= 1'b0;
        end
    endtask

    task check(input cond, input [255:0] msg);
        begin
            if (cond) begin
                pass_cnt = pass_cnt + 1;
                $display("[PASS] %0s", msg);
            end else begin
                fail_cnt = fail_cnt + 1;
                $display("[FAIL] %0s", msg);
            end
        end
    endtask

    initial begin
        $dumpfile("build/tb_sr_latch.vcd");
        $dumpvars(0, tb_sr_latch);

        // Reset
        repeat (5) @(posedge aclk);
        aresetn = 1'b1;
        repeat (3) @(posedge aclk);

        // 1. Version & Reset-Zustand
        axi_read(REG_VERSION, rd);
        check(rd == `SR_LATCH_HW_VERSION, "REG_VERSION == SR_LATCH_HW_VERSION");
        axi_read(6'h1C, rd);
        check(rd == {5'd30, 4'd11, 6'd26, 5'd12, 6'd34, 6'd56}, "REG_BUILD_TS == SIM fallback");

        axi_read(REG_STATUS, rd);
        check(rd[0] == 1'b0 && rd[1] == 1'b1 && rd[8:6] == OP_INIT, "Reset: Q=0, /Q=1, OP_INIT");

        // 2. Modus 0 (NOR Active-High)
        axi_write(REG_INPUTS, 32'h5); // S=1, R=0, EN=1
        repeat (2) @(posedge aclk);
        axi_read(REG_STATUS, rd);
        check(rd[0] == 1'b1 && rd[1] == 1'b0 && rd[8:6] == OP_SET, "NOR SET: Q=1, /Q=0");

        axi_write(REG_INPUTS, 32'h4); // S=0, R=0, EN=1 -> HOLD
        repeat (2) @(posedge aclk);
        axi_read(REG_STATUS, rd);
        check(rd[0] == 1'b1 && rd[1] == 1'b0 && rd[8:6] == OP_HOLD, "NOR HOLD nach SET: Q=1");

        axi_write(REG_INPUTS, 32'h6); // S=0, R=1, EN=1 -> RESET
        repeat (2) @(posedge aclk);
        axi_read(REG_STATUS, rd);
        check(rd[0] == 1'b0 && rd[1] == 1'b1 && rd[8:6] == OP_RESET, "NOR RESET: Q=0, /Q=1");

        axi_write(REG_INPUTS, 32'h7); // S=1, R=1 -> INVALID (NOR: Q=0, /Q=0)
        repeat (2) @(posedge aclk);
        axi_read(REG_STATUS, rd);
        check(rd[0] == 1'b0 && rd[1] == 1'b0 && rd[3] == 1'b1 && rd[8:6] == OP_INVALID,
              "NOR INVALID: Q=0, /Q=0, invalid=1");

        axi_read(REG_INVALID_CNT, rd);
        check(rd == 32'd1, "NOR invalid_cnt == 1");

        // 3. Race-Condition (NOR, Policy Q0 -> Q1 -> LFSR)
        axi_write(REG_CTRL, 32'h40); // mode=0, policy=0 (Q0), sim_release=1
        repeat (2) @(posedge aclk);
        axi_read(REG_STATUS, rd);
        check(rd[0] == 1'b0 && rd[1] == 1'b1 && rd[4] == 1'b1 && rd[8:6] == OP_RACE,
              "NOR Race Policy Q0: Q=0, /Q=1, race_flag=1");

        axi_write(REG_INPUTS, 32'h7); // wieder INVALID
        repeat (2) @(posedge aclk);
        axi_write(REG_CTRL, 32'h44); // mode=0, policy=1 (Q1), sim_release=1
        repeat (2) @(posedge aclk);
        axi_read(REG_STATUS, rd);
        check(rd[0] == 1'b1 && rd[1] == 1'b0 && rd[4] == 1'b1 && rd[8:6] == OP_RACE,
              "NOR Race Policy Q1: Q=1, /Q=0, race_flag=1");

        axi_write(REG_INPUTS, 32'h7); // wieder INVALID
        repeat (2) @(posedge aclk);
        axi_write(REG_CTRL, 32'h48); // mode=0, policy=2 (LFSR), sim_release=1
        repeat (2) @(posedge aclk);
        axi_read(REG_STATUS, rd);
        check((rd[0] ^ rd[1]) == 1'b1 && rd[3] == 1'b0 && rd[4] == 1'b1,
              "NOR Race Policy LFSR: komplementaer + race_flag=1");

        axi_read(REG_RACE_CNT, rd);
        check(rd == 32'd3, "race_cnt == 3 nach 3 NOR-Races");

        // 4. Modus 1 (NAND Active-Low)
        axi_write(REG_CTRL, 32'h11); // mode=1 (NAND) + soft_reset (setzt S=1, R=1)
        repeat (2) @(posedge aclk);
        axi_read(REG_STATUS, rd);
        check(rd[0] == 1'b0 && rd[1] == 1'b1 && rd[10:9] == 2'd1 && rd[8:6] == OP_INIT,
              "NAND Init: Q=0, /Q=1, mode_echo=1");

        axi_write(REG_INPUTS, 32'h6); // /S=0, /R=1 -> SET
        repeat (2) @(posedge aclk);
        axi_read(REG_STATUS, rd);
        check(rd[0] == 1'b1 && rd[1] == 1'b0 && rd[8:6] == OP_SET, "NAND SET (/S=0,/R=1): Q=1");

        axi_write(REG_INPUTS, 32'h7); // /S=1, /R=1 -> HOLD
        repeat (2) @(posedge aclk);
        axi_read(REG_STATUS, rd);
        check(rd[0] == 1'b1 && rd[8:6] == OP_HOLD, "NAND HOLD (/S=1,/R=1): Q=1");

        axi_write(REG_INPUTS, 32'h5); // /S=1, /R=0 -> RESET
        repeat (2) @(posedge aclk);
        axi_read(REG_STATUS, rd);
        check(rd[0] == 1'b0 && rd[1] == 1'b1 && rd[8:6] == OP_RESET, "NAND RESET (/S=1,/R=0): Q=0");

        axi_write(REG_INPUTS, 32'h4); // /S=0, /R=0 -> INVALID (NAND: Q=1, /Q=1)
        repeat (2) @(posedge aclk);
        axi_read(REG_STATUS, rd);
        check(rd[0] == 1'b1 && rd[1] == 1'b1 && rd[3] == 1'b1 && rd[8:6] == OP_INVALID,
              "NAND INVALID: Q=1, /Q=1, invalid=1");

        axi_write(REG_CTRL, 32'h41); // mode=1, policy=0, sim_release=1 (/S=/R -> 11)
        repeat (2) @(posedge aclk);
        axi_read(REG_STATUS, rd);
        check(rd[0] == 1'b0 && rd[1] == 1'b1 && rd[4] == 1'b1 && rd[8:6] == OP_RACE,
              "NAND Race 00->11: Q=0, /Q=1, race_flag=1");

        // 5. Modus 2 (Gated SR)
        axi_write(REG_CTRL, 32'h12); // mode=2 (Gated) + soft_reset
        repeat (2) @(posedge aclk);
        axi_write(REG_INPUTS, 32'h1); // EN=0, S=1, R=0 -> muss blockieren!
        repeat (2) @(posedge aclk);
        axi_read(REG_STATUS, rd);
        check(rd[0] == 1'b0 && rd[8:6] == OP_LOCKED, "Gated EN=0 blockiert S=1: Q=0, OP_LOCKED");

        axi_write(REG_INPUTS, 32'h5); // EN=1, S=1, R=0 -> SET
        repeat (2) @(posedge aclk);
        axi_read(REG_STATUS, rd);
        check(rd[0] == 1'b1 && rd[8:6] == OP_SET, "Gated EN=1 SET: Q=1");

        axi_write(REG_INPUTS, 32'h7); // EN=1, S=1, R=1 -> INVALID (4-NAND: Q=1, /Q=1)
        repeat (2) @(posedge aclk);
        axi_read(REG_STATUS, rd);
        check(rd[0] == 1'b1 && rd[1] == 1'b1 && rd[3] == 1'b1, "Gated INVALID: Q=1, /Q=1");

        axi_write(REG_INPUTS, 32'h3); // EN=0 bei S=1, R=1 -> Race durch Gate-Sperre
        repeat (2) @(posedge aclk);
        axi_read(REG_STATUS, rd);
        check(rd[3] == 1'b0 && rd[4] == 1'b1 && rd[8:6] == OP_RACE,
              "Gated EN 1->0 aus INVALID loest Race aus");

        // 6. Entprell-Demo (NOR-Modus)
        axi_write(REG_CTRL, 32'h30); // mode=0, soft_reset + clear_cnt
        repeat (2) @(posedge aclk);
        axi_write(REG_INPUTS, 32'h4); // bounce_target=0 (S), EN=1, S=0, R=0
        axi_read(REG_CHANGE_CNT, cnt_before);

        axi_write(REG_CTRL, 32'h80); // bounce_trig=1
        saw_bounce_low = 0;
        q_dropped      = 0;
        for (k = 0; k < 40; k = k + 1) begin
            @(posedge aclk);
            if (dut.u_core.bounce_active && !dut.u_core.s_eff)
                saw_bounce_low = 1;
            if (k >= 2 && !dut.u_core.q)
                q_dropped = 1;
        end
        check(saw_bounce_low == 1, "Prell-Demo S: s_eff prellte sichtbar auf 0");
        check(q_dropped == 0, "Prell-Demo S: Q blieb nach 1. Flanke stabil 1");

        axi_read(REG_CHANGE_CNT, rd);
        check(rd == cnt_before + 32'd1, "Prell-Demo S: genau 1 Q-Wechsel trotz Prellen");

        // Prell-Demo auf R (bounce_target=1)
        axi_write(REG_INPUTS, 32'hC); // bounce_target=1 (R), EN=1, S=0, R=0
        axi_write(REG_CTRL, 32'h80);  // bounce_trig=1
        repeat (45) @(posedge aclk);
        axi_read(REG_STATUS, rd);
        check(rd[0] == 1'b0 && rd[11] == 1'b0, "Prell-Demo R: Q=0 und Prellburst beendet");
        axi_read(REG_CHANGE_CNT, rd);
        check(rd == cnt_before + 32'd2, "Prell-Demo R: genau 1 weiterer Q-Wechsel");

        // 7. Clear Counters & Soft-Reset
        axi_write(REG_CTRL, 32'h30); // soft_reset + clear_cnt
        repeat (2) @(posedge aclk);
        axi_read(REG_CHANGE_CNT, rd);
        check(rd == 32'd0, "clear_cnt: change_cnt == 0");
        axi_read(REG_RACE_CNT, rd);
        check(rd == 32'd0, "clear_cnt: race_cnt == 0");


        // Regressionstest: Atomarer Moduswechsel ohne Phantom-INVALID / Phantom-RACE
        axi_write(6'h00, 32'h0000_0030);
        @(posedge aclk); @(posedge aclk);
        axi_write(6'h00, 32'h0000_0001); // NOR -> NAND
        @(posedge aclk); @(posedge aclk);
        axi_read(6'h08, rd);
        check(rd[0]===0 && rd[1]===1 && rd[3]===0 && rd[8:6]===3'd0 && rd[12]===1 && rd[13]===1, "NOR->NAND: INIT + 11");
        axi_read(6'h10, rd);
        check(rd == 32'd0, "NOR->NAND: invalid_cnt == 0");
        axi_write(6'h00, 32'h0000_0000); // NAND -> NOR
        @(posedge aclk); @(posedge aclk);
        axi_read(6'h14, rd);
        check(rd == 32'd0, "NAND->NOR: race_cnt == 0");
        axi_write(6'h00, 32'h0000_0001); @(posedge aclk);
        axi_write(6'h04, 32'h0000_0004); @(posedge aclk); @(posedge aclk); // NAND INVALID
        axi_write(6'h00, 32'h0000_0000); @(posedge aclk); @(posedge aclk); // -> NOR
        axi_read(6'h14, rd);
        check(rd == 32'd0, "NAND INVALID->NOR: race_cnt == 0");
        $display("========================================");
        
    
    // --- D-Latch Tests (Modus 3) ---
    axi_write(6'h00, 32'h0000_0023); // mode=3 (DLATCH) + clear_cnt
    axi_read(6'h08, rd);
    check(rd[0] == 1'b0 && rd[14] == 1'b1 && rd[10:9] == 2'd3 && (rd[8:6] == 3'd0 || rd[8:6] == 3'd3), "DLATCH: Mode=3, Q=0, EN=1");
    axi_write(6'h04, 32'h0000_0007); // EN=1, D=1, R=1 (R ignoriert)
    axi_read(6'h08, rd);
    check(rd[0] == 1'b1 && rd[1] == 1'b0 && rd[8:6] == 3'd2, "DLATCH: EN=1, D=1 -> Q=1, SET");
    axi_write(6'h04, 32'h0000_0004); // EN=1, D=0
    axi_read(6'h08, rd);
    check(rd[0] == 1'b0 && rd[8:6] == 3'd3, "DLATCH: EN=1, D=0 -> Q=0, RESET");
    axi_write(6'h04, 32'h0000_0001); // EN=0, D=1 -> LOCKED
    axi_read(6'h08, rd);
    check(rd[0] == 1'b0 && rd[8:6] == 3'd6, "DLATCH: EN=0, D=1 -> Q=0 gehalten, LOCKED");
    axi_read(6'h10, rd); check(rd == 32'd0, "DLATCH: invalid_cnt bleibt 0");
    axi_read(6'h14, rd); check(rd == 32'd0, "DLATCH: race_cnt bleibt 0");
    axi_write(6'h00, 32'h0000_0023); // clear_cnt, mode=3
    axi_write(6'h04, 32'h0000_0004); // EN=1, D=0, bounce_target=0 (D)
    axi_write(6'h00, 32'h0000_0083); // bounce_trig=1
    repeat (40) @(posedge aclk);
    axi_read(6'h0C, rd);
    check(rd >= 32'd4, "DLATCH: Prell-Demo auf D laesst Q mehrfach kippen");
    // DLATCH_TESTS_DONE

    // --- Event-Log Tests (E: 0x20..0x30) ---
    axi_write(6'h2C, 32'h0000_0002); // clear FIFO
    axi_read(6'h20, rd);
    check(rd == 32'd0, "EVTLOG: FIFO nach Clear/Reset leer");
    axi_read(6'h30, rd); t0 = rd;
    repeat (5) @(posedge aclk);
    axi_read(6'h30, rd);
    check(rd > t0, "EVTLOG: REG_TIME_NOW laeuft hoch");
    axi_write(6'h00, 32'h0000_0000); // NOR
    repeat (2) @(posedge aclk);
    axi_write(6'h2C, 32'h0000_0002); // clear
    axi_write(6'h04, 32'h0000_0001); // SET (S=1)
    axi_read(6'h20, rd);
    check(rd[6:0] == 7'd1, "EVTLOG: SET erzeugt 1 Eintrag");
    axi_read(6'h24, t1); axi_read(6'h28, d1); axi_read(6'h28, rd);
    check(d1 == rd && d1[0] == 1'b1 && d1[8:6] == 3'd2, "EVTLOG: Nicht-destruktives Lesen & SET-Bits");
    axi_write(6'h2C, 32'h0000_0001); // POP
    axi_read(6'h20, rd);
    check(rd[6:0] == 7'd0, "EVTLOG: POP entfernt aeltesten Eintrag");
    axi_write(6'h04, 32'h0000_0002); // RESET
    axi_write(6'h04, 32'h0000_0003); // INVALID
    axi_write(6'h00, 32'h0000_0040); // sim_release -> RACE
    axi_read(6'h20, rd);
    check(rd[6:0] >= 7'd3, "EVTLOG: Folge RESET->INVALID->RACE aufgezeichnet");
    axi_read(6'h24, t0); axi_write(6'h2C, 32'h0000_0001);
    axi_read(6'h24, t1); axi_read(6'h28, d1); axi_write(6'h2C, 32'h0000_0001);
    axi_read(6'h24, t2); axi_read(6'h28, d2); axi_write(6'h2C, 32'h0000_0001);
    check(d1[8:6] == 3'd4 && d2[8:6] == 3'd5 && (t2 > t1), "EVTLOG: INVALID->RACE Reihenfolge & Zeitstempel");
    axi_write(6'h2C, 32'h0000_0002); // clear
    for (k = 0; k < 70; k = k + 1) axi_write(6'h04, (k[0] ? 32'h0000_0001 : 32'h0000_0002));
    axi_read(6'h20, rd);
    check(rd[6:0] == 7'd64 && rd[15] == 1'b1 && rd[31:16] > 16'd0, "EVTLOG: Overflow bei >64 Eintraegen");
    axi_write(6'h2C, 32'h0000_0002);
    axi_read(6'h20, rd);
    check(rd == 32'd0, "EVTLOG: Clear setzt count/overflow/dropped zurueck");
    // EVTLOG_TESTS_DONE

    $display("TB SUMMARY: %0d PASSED, %0d FAILED", pass_cnt, fail_cnt);
        $display("========================================");
        if (fail_cnt != 0)
            $fatal(1, "Simulation failed!");
        $finish;
    end

endmodule
