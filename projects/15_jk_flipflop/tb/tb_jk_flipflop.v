`timescale 1ns / 1ps

module tb_jk_flipflop;

    localparam [4:0] ADDR_CTRL       = 5'h00;
    localparam [4:0] ADDR_INPUTS     = 5'h04;
    localparam [4:0] ADDR_STATUS     = 5'h08;
    localparam [4:0] ADDR_CLK_CNT    = 5'h0C;
    localparam [4:0] ADDR_TOGGLE_CNT = 5'h10;
    localparam [4:0] ADDR_DIV_INFO   = 5'h14;
    localparam [4:0] ADDR_VERSION    = 5'h18;

    localparam [2:0] OP_HOLD    = 3'd0;
    localparam [2:0] OP_RESET   = 3'd1;
    localparam [2:0] OP_SET     = 3'd2;
    localparam [2:0] OP_TOGGLE  = 3'd3;
    localparam [2:0] OP_PRESET  = 3'd4;
    localparam [2:0] OP_CLEAR   = 3'd5;
    localparam [2:0] OP_INVALID = 3'd6;
    localparam [2:0] OP_INIT    = 3'd7;

    reg         aclk    = 1'b0;
    reg         aresetn = 1'b0;
    reg  [4:0]  awaddr  = 5'd0;
    reg  [2:0]  awprot  = 3'd0;
    reg         awvalid = 1'b0;
    wire        awready;
    reg  [31:0] wdata   = 32'd0;
    reg  [3:0]  wstrb   = 4'hF;
    reg         wvalid  = 1'b0;
    wire        wready;
    wire [1:0]  bresp;
    wire        bvalid;
    reg         bready  = 1'b0;
    reg  [4:0]  araddr  = 5'd0;
    reg  [2:0]  arprot  = 3'd0;
    reg         arvalid = 1'b0;
    wire        arready;
    wire [31:0] rdata;
    wire [1:0]  rresp;
    wire        rvalid;
    reg         rready  = 1'b0;

    integer err_cnt = 0;
    integer chk_cnt = 0;
    reg [31:0] rd_val;
    reg [31:0] clk_before;
    reg [31:0] tog_before;

    always #5 aclk = ~aclk; // 100 MHz

    axi_jk_flipflop #(
        .C_S_AXI_DATA_WIDTH (32),
        .C_S_AXI_ADDR_WIDTH (5),
        .SIM_MODE           (1)
    ) dut (
        .S_AXI_ACLK    (aclk),
        .S_AXI_ARESETN (aresetn),
        .S_AXI_AWADDR  (awaddr),
        .S_AXI_AWPROT  (awprot),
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
        .S_AXI_ARPROT  (arprot),
        .S_AXI_ARVALID (arvalid),
        .S_AXI_ARREADY (arready),
        .S_AXI_RDATA   (rdata),
        .S_AXI_RRESP   (rresp),
        .S_AXI_RVALID  (rvalid),
        .S_AXI_RREADY  (rready)
    );

    task axi_write;
        input [4:0]  addr;
        input [31:0] data;
        begin
            @(negedge aclk);
            awaddr  = addr;
            wdata   = data;
            wstrb   = 4'hF;
            awvalid = 1'b1;
            wvalid  = 1'b1;
            bready  = 1'b1;

            @(posedge aclk);
            while (!(awready && wready)) @(posedge aclk);

            @(negedge aclk);
            awvalid = 1'b0;
            wvalid  = 1'b0;

            @(posedge aclk);
            while (!bvalid) @(posedge aclk);

            @(negedge aclk);
            bready = 1'b0;
            // 2 Takte warten, bis Core-Register und Zaehler synchron uebernommen sind
            repeat (2) @(posedge aclk);
        end
    endtask

    task axi_read;
        input  [4:0]  addr;
        output [31:0] data;
        begin
            @(negedge aclk);
            araddr  = addr;
            arvalid = 1'b1;
            rready  = 1'b1;

            @(posedge aclk);
            while (!arready) @(posedge aclk);

            @(negedge aclk);
            arvalid = 1'b0;

            @(posedge aclk);
            while (!rvalid) @(posedge aclk);
            data = rdata;

            @(negedge aclk);
            rready = 1'b0;
        end
    endtask

    task check_eq;
        input [255:0] label;
        input [31:0]  got;
        input [31:0]  exp;
        begin
            chk_cnt = chk_cnt + 1;
            if (got !== exp) begin
                $display("[FAIL] %0s: got=0x%08h (%0d), exp=0x%08h (%0d)", label, got, got, exp, exp);
                err_cnt = err_cnt + 1;
            end
        end
    endtask

    task check_status;
        input [255:0] label;
        input         exp_q;
        input         exp_qn;
        input         exp_inv;
        input [2:0]   exp_last_op;
        begin
            axi_read(ADDR_STATUS, rd_val);
            chk_cnt = chk_cnt + 1;
            if ((rd_val[0]   !== exp_q)   ||
                (rd_val[1]   !== exp_qn)  ||
                (rd_val[4]   !== exp_inv) ||
                (rd_val[8:6] !== exp_last_op)) begin
                $display("[FAIL] %0s: Q=%0b(exp %0b) /Q=%0b(exp %0b) INV=%0b(exp %0b) OP=%0d(exp %0d)",
                         label, rd_val[0], exp_q, rd_val[1], exp_qn, rd_val[4], exp_inv, rd_val[8:6], exp_last_op);
                err_cnt = err_cnt + 1;
            end
        end
    endtask

    initial begin
        $dumpfile("out/jk_flipflop.vcd");
        $dumpvars(0, tb_jk_flipflop);

        // 1. Hardware-Reset & Version
        aresetn = 1'b0;
        repeat (4) @(posedge aclk);
        aresetn = 1'b1;
        repeat (2) @(posedge aclk);

        axi_read(ADDR_VERSION, rd_val);
        check_eq("REG_VERSION", rd_val, 32'h1501_0001);
        check_status("INIT", 1'b0, 1'b1, 1'b0, OP_INIT);

        // 2. HOLD (J=0, K=0) per Single-Step
        axi_write(ADDR_INPUTS, 32'h00); // J=0, K=0
        axi_write(ADDR_CTRL,   32'h0A); // enable=0, speed_sel=1, step=1
        check_status("HOLD_0", 1'b0, 1'b1, 1'b0, OP_HOLD);
        axi_read(ADDR_CLK_CNT, rd_val);
        check_eq("CLK_CNT_AFTER_HOLD", rd_val, 32'd1);
        axi_read(ADDR_TOGGLE_CNT, rd_val);
        check_eq("TOG_CNT_AFTER_HOLD", rd_val, 32'd0);

        // 3. SET (J=1, K=0) + Kombinatorische Vorschau pruefen
        axi_write(ADDR_INPUTS, 32'h01); // J=1, K=0
        axi_read(ADDR_STATUS, rd_val);
        check_eq("PREVIEW_NEXT_OP_SET", {29'd0, rd_val[11:9]}, {29'd0, OP_SET});
        check_eq("PREVIEW_QNEXT_SET",   {31'd0, rd_val[12]},   32'd1);
        axi_write(ADDR_CTRL,   32'h0A); // Single-Step
        check_status("SET", 1'b1, 1'b0, 1'b0, OP_SET);

        // 4. HOLD bei Q=1 (J=0, K=0)
        axi_write(ADDR_INPUTS, 32'h00);
        axi_write(ADDR_CTRL,   32'h0A);
        check_status("HOLD_1", 1'b1, 1'b0, 1'b0, OP_HOLD);

        // 5. RESET (J=0, K=1)
        axi_write(ADDR_INPUTS, 32'h02); // J=0, K=1
        axi_write(ADDR_CTRL,   32'h0A);
        check_status("RESET", 1'b0, 1'b1, 1'b0, OP_RESET);

        // 6. TOGGLE 2x (J=1, K=1)
        axi_write(ADDR_INPUTS, 32'h03); // J=1, K=1
        axi_write(ADDR_CTRL,   32'h0A); // 0 -> 1
        check_status("TOGGLE_0_TO_1", 1'b1, 1'b0, 1'b0, OP_TOGGLE);
        axi_write(ADDR_CTRL,   32'h0A); // 1 -> 0
        check_status("TOGGLE_1_TO_0", 1'b0, 1'b1, 1'b0, OP_TOGGLE);

        // 7. Manual-CLK steigende Flanke (bit 4 in REG_INPUTS) im Hold-Modus
        axi_write(ADDR_INPUTS, 32'h13); // J=1, K=1, manual_clk=1 (0->1)
        check_status("MANUAL_CLK_RISE", 1'b1, 1'b0, 1'b0, OP_TOGGLE);
        axi_read(ADDR_STATUS, rd_val);
        check_eq("CLK_VIS_MANUAL_HIGH", {31'd0, rd_val[3]}, 32'd1);
        axi_write(ADDR_INPUTS, 32'h03); // manual_clk=0 (fallende Flanke darf nicht takten)
        check_status("MANUAL_CLK_FALL_NO_TOGGLE", 1'b1, 1'b0, 1'b0, OP_TOGGLE);

        // 8. Vorrang-CLEAR (clear=1 -> Q=0, /Q=1 sofort ohne Takt)
        axi_write(ADDR_INPUTS, 32'h0B); // J=1, K=1, clear=1
        check_status("ASYNC_CLEAR", 1'b0, 1'b1, 1'b0, OP_CLEAR);
        // Step waehrend clear=1 darf Q nicht aendern
        axi_write(ADDR_CTRL, 32'h0A);
        check_status("CLEAR_OVERRIDES_CLK", 1'b0, 1'b1, 1'b0, OP_CLEAR);

        // 9. Vorrang-PRESET (preset=1 -> Q=1, /Q=0 sofort)
        axi_write(ADDR_INPUTS, 32'h04); // preset=1
        check_status("ASYNC_PRESET", 1'b1, 1'b0, 1'b0, OP_PRESET);

        // 10. Verbotener Zustand (preset=1 & clear=1 -> Q=1, /Q=1, invalid=1)
        axi_write(ADDR_INPUTS, 32'h0C); // preset=1, clear=1
        check_status("INVALID_PRE_CLR", 1'b1, 1'b1, 1'b1, OP_INVALID);
        // Gleichzeitiges Loslassen stellt komplementaere Ausgaenge wieder her
        axi_write(ADDR_INPUTS, 32'h00);
        axi_read(ADDR_STATUS, rd_val);
        check_eq("RECOVER_COMPLEMENTARY", {31'd0, (rd_val[0] ^ rd_val[1])}, 32'd1);
        check_eq("RECOVER_INVALID_CLEARED", {31'd0, rd_val[4]}, 32'd0);

        // 11. Auto-Takt (SIM_MODE=1, speed_sel=3 -> Periode 8 Takte, J=1, K=1)
        axi_write(ADDR_INPUTS, 32'h03); // J=1, K=1
        axi_read(ADDR_CLK_CNT, clk_before);
        axi_read(ADDR_TOGGLE_CNT, tog_before);
        axi_write(ADDR_CTRL, 32'h07);   // enable=1, speed_sel=3
        repeat (40) @(posedge aclk);    // ~5 Perioden
        axi_write(ADDR_CTRL, 32'h06);   // enable=0 (Hold)
        axi_read(ADDR_CLK_CNT, rd_val);
        chk_cnt = chk_cnt + 1;
        if (rd_val < (clk_before + 32'd4)) begin
            $display("[FAIL] AUTO_CLK_CNT: before=%0d after=%0d", clk_before, rd_val);
            err_cnt = err_cnt + 1;
        end
        axi_read(ADDR_TOGGLE_CNT, rd_val);
        chk_cnt = chk_cnt + 1;
        if (rd_val < (tog_before + 32'd4)) begin
            $display("[FAIL] AUTO_TOG_CNT: before=%0d after=%0d", tog_before, rd_val);
            err_cnt = err_cnt + 1;
        end

        // 12. clear_cnt (bit 5) setzt nur Zaehler zurueck
        axi_write(ADDR_CTRL, 32'h22); // clear_cnt=1, enable=0, speed_sel=1
        axi_read(ADDR_CLK_CNT, rd_val);
        check_eq("CLEAR_CNT_CLK", rd_val, 32'd0);
        axi_read(ADDR_TOGGLE_CNT, rd_val);
        check_eq("CLEAR_CNT_TOG", rd_val, 32'd0);

        // 13. soft_reset (bit 4) setzt FF, Eingaenge und Zaehler zurueck
        axi_write(ADDR_INPUTS, 32'h04); // preset=1 -> Q=1
        check_status("BEFORE_SOFT_RST", 1'b1, 1'b0, 1'b0, OP_PRESET);
        axi_write(ADDR_CTRL, 32'h10);   // soft_reset=1
        check_status("AFTER_SOFT_RST", 1'b0, 1'b1, 1'b0, OP_INIT);
        axi_read(ADDR_INPUTS, rd_val);
        check_eq("INPUTS_AFTER_SOFT_RST", rd_val, 32'd0);

        if (err_cnt == 0) begin
            $display("=== TB PASS: %0d/%0d Checks bestanden (0 Fehler) ===", chk_cnt, chk_cnt);
        end else begin
            $display("=== TB FAIL: %0d Fehler bei %0d Checks ===", err_cnt, chk_cnt);
        end

        $finish;
    end

endmodule
