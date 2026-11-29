`timescale 1ns / 1ps

module tb_jk_counter;
    localparam [5:0] REG_CTRL         = 6'h00;
    localparam [5:0] REG_LOAD         = 6'h04;
    localparam [5:0] REG_STATUS       = 6'h08;
    localparam [5:0] REG_JK_STATE     = 6'h0C;
    localparam [5:0] REG_RIPPLE_TRACE = 6'h10;
    localparam [5:0] REG_CLK_CNT      = 6'h14;
    localparam [5:0] REG_GLITCH_CNT   = 6'h18;
    localparam [5:0] REG_OVERRUN_CNT  = 6'h1C;
    localparam [5:0] REG_DIV_INFO     = 6'h20;
    localparam [5:0] REG_VERSION      = 6'h24;

    reg         aclk    = 1'b0;
    reg         aresetn = 1'b0;

    reg  [5:0]  awaddr  = 6'd0;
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

    reg  [5:0]  araddr  = 6'd0;
    reg  [2:0]  arprot  = 3'd0;
    reg         arvalid = 1'b0;
    wire        arready;

    wire [31:0] rdata;
    wire [1:0]  rresp;
    wire        rvalid;
    reg         rready  = 1'b0;

    integer pass_cnt = 0;
    integer fail_cnt = 0;
    reg [31:0] rd;

    always #5 aclk = ~aclk;

    axi_jk_counter #(
        .C_S_AXI_DATA_WIDTH (32),
        .C_S_AXI_ADDR_WIDTH (6),
        .SIM_MODE           (1)
    ) dut (
        .s_axi_aclk    (aclk),
        .s_axi_aresetn (aresetn),
        .s_axi_awaddr  (awaddr),
        .s_axi_awprot  (awprot),
        .s_axi_awvalid (awvalid),
        .s_axi_awready (awready),
        .s_axi_wdata   (wdata),
        .s_axi_wstrb   (wstrb),
        .s_axi_wvalid  (wvalid),
        .s_axi_wready  (wready),
        .s_axi_bresp   (bresp),
        .s_axi_bvalid  (bvalid),
        .s_axi_bready  (bready),
        .s_axi_araddr  (araddr),
        .s_axi_arprot  (arprot),
        .s_axi_arvalid (arvalid),
        .s_axi_arready (arready),
        .s_axi_rdata   (rdata),
        .s_axi_rresp   (rresp),
        .s_axi_rvalid  (rvalid),
        .s_axi_rready  (rready)
    );

    task automatic axi_write(input [5:0] addr, input [31:0] val);
        begin
            @(posedge aclk);
            awaddr  <= addr;
            wdata   <= val;
            wstrb   <= 4'hF;
            awvalid <= 1'b1;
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

    task automatic axi_read(input [5:0] addr, output [31:0] val);
        begin
            @(posedge aclk);
            araddr  <= addr;
            arvalid <= 1'b1;
            rready  <= 1'b1;
            wait (arready);
            @(posedge aclk);
            arvalid <= 1'b0;
            wait (rvalid);
            val = rdata;
            @(posedge aclk);
            rready  <= 1'b0;
        end
    endtask

    task automatic wait_cycles(input integer n);
        integer i;
        begin
            for (i = 0; i < n; i = i + 1) @(posedge aclk);
        end
    endtask

    task automatic check_eq(
        input [31:0] got,
        input [31:0] exp,
        input [255:0] msg
    );
        begin
            if (got === exp) begin
                pass_cnt = pass_cnt + 1;
                $display("  [PASS] %0s (0x%0h)", msg, got);
            end else begin
                fail_cnt = fail_cnt + 1;
                $display("  [FAIL] %0s: got 0x%0h, expected 0x%0h", msg, got, exp);
            end
        end
    endtask

    // Helper: pack REG_CTRL word
    function [31:0] ctrl_word(
        input       en,
        input [1:0] spd,
        input       step,
        input       srst,
        input       clrcnt,
        input [1:0] mode,
        input       dir,
        input [2:0] tpd,
        input       substep,
        input       mclk
    );
        ctrl_word = {18'd0, mclk, substep, tpd, dir, mode, clrcnt, srst, step, spd, en};
    endfunction

    initial begin
        $dumpfile("tb_jk_counter.vcd");
        $dumpvars(0, tb_jk_counter);

        aresetn = 1'b0;
        wait_cycles(5);
        aresetn = 1'b1;
        wait_cycles(3);

        $display("=== 1. Version & Reset Defaults ===");
        axi_read(REG_VERSION, rd);
        check_eq(rd, 32'h1601_0001, "REG_VERSION == 0x16010001");
        axi_read(REG_STATUS, rd);
        check_eq(rd[3:0],  4'h0, "Initial q_sync == 0");
        check_eq(rd[7:4],  4'h0, "Initial q_async == 0");
        check_eq(rd[14],   1'b0, "Initial mismatch == 0");
        axi_read(REG_CTRL, rd);
        check_eq(rd[7:6],  2'd2, "Default mode == COMPARE (2)");
        check_eq(rd[11:9], 3'd4, "Default tpd_sel == 4");

        $display("=== 2. Worst-Case UP 0111 -> 1000 (tpd_sel=0, 1 cycle/stage) ===");
        axi_write(REG_LOAD, 32'h0000_0017); // load_val=7, load_pulse=1
        wait_cycles(3);
        axi_read(REG_JK_STATE, rd);
        check_eq(rd[3:0],   4'hF, "Sync JK inputs at 0111 == 1111");
        check_eq(rd[19:16], 4'h8, "Sync preview at 0111 == 1000");

        axi_write(REG_CTRL, ctrl_word(0, 2'd1, 1, 0, 0, 2'd2, 0, 3'd0, 0, 0));
        wait_cycles(10);
        axi_read(REG_STATUS, rd);
        check_eq(rd[3:0], 4'h8, "UP 0111->1000 q_sync == 8");
        check_eq(rd[7:4], 4'h8, "UP 0111->1000 q_async == 8");
        check_eq(rd[13],  1'b0, "UP ripple settled (busy==0)");
        check_eq(rd[14],  1'b0, "UP mismatch cleared");

        axi_read(REG_RIPPLE_TRACE, rd);
        check_eq(rd[3:0],   4'h6, "Trace hop0 == 0110 (6)");
        check_eq(rd[7:4],   4'h4, "Trace hop1 == 0100 (4)");
        check_eq(rd[11:8],  4'h0, "Trace hop2 == 0000 (0)");
        check_eq(rd[15:12], 4'h8, "Trace hop3 == 1000 (8)");
        check_eq(rd[18:16], 3'd4, "Trace hop_count == 4");
        check_eq(rd[22:19], 4'h7, "Trace start == 7");
        check_eq(rd[26:23], 4'h8, "Trace final == 8");
        check_eq(rd[27],    1'b1, "Trace had_glitch == 1");

        axi_read(REG_GLITCH_CNT, rd);
        check_eq(rd, 32'd3, "Glitch counter == 3 transient states");

        $display("=== 3. Worst-Case DOWN 1000 -> 0111 (tpd_sel=0) ===");
        axi_write(REG_CTRL, ctrl_word(0, 2'd1, 1, 0, 0, 2'd2, 1, 3'd0, 0, 0));
        wait_cycles(10);
        axi_read(REG_STATUS, rd);
        check_eq(rd[3:0], 4'h7, "DOWN 1000->0111 q_sync == 7");
        check_eq(rd[7:4], 4'h7, "DOWN 1000->0111 q_async == 7");
        axi_read(REG_RIPPLE_TRACE, rd);
        check_eq(rd[15:0],  16'h7FB9, "DOWN trace hops == 9->B->F->7");
        check_eq(rd[18:16], 3'd4,     "DOWN trace hop_count == 4");

        $display("=== 4. Slow-Mo Propagation (tpd_sel=4, 8 cyc/stage) ===");
        axi_write(REG_LOAD, 32'h0000_0017); // 0111
        wait_cycles(3);
        axi_write(REG_CTRL, ctrl_word(0, 2'd1, 1, 0, 0, 2'd2, 0, 3'd4, 0, 0));
        wait_cycles(2);
        axi_read(REG_STATUS, rd);
        check_eq(rd[3:0], 4'h8, "Slow-Mo mid-flight q_sync == 8");
        check_eq(rd[7:4], 4'h6, "Slow-Mo mid-flight q_async == 6");
        check_eq(rd[13],  1'b1, "Slow-Mo ripple_busy == 1");
        check_eq(rd[14],  1'b1, "Slow-Mo mismatch == 1");
        wait_cycles(40);
        axi_read(REG_STATUS, rd);
        check_eq(rd[7:4], 4'h8, "Slow-Mo settled q_async == 8");
        check_eq(rd[14],  1'b0, "Slow-Mo settled mismatch == 0");

        $display("=== 5. Manual Sub-Step Mode (tpd_sel=7) ===");
        axi_write(REG_LOAD, 32'h0000_0017); // 0111
        wait_cycles(3);
        axi_write(REG_CTRL, ctrl_word(0, 2'd1, 1, 0, 0, 2'd2, 0, 3'd7, 0, 0));
        wait_cycles(4);
        axi_read(REG_STATUS, rd);
        check_eq(rd[7:4],   4'h6,   "Sub-Step 0: q_async == 6");
        check_eq(rd[18:16], 3'b001, "Sub-Step 0: tpd_pending == 001");

        axi_write(REG_CTRL, ctrl_word(0, 2'd1, 0, 0, 0, 2'd2, 0, 3'd7, 1, 0));
        wait_cycles(4);
        axi_read(REG_STATUS, rd);
        check_eq(rd[7:4],   4'h4,   "Sub-Step 1: q_async == 4");
        check_eq(rd[18:16], 3'b010, "Sub-Step 1: tpd_pending == 010");

        axi_write(REG_CTRL, ctrl_word(0, 2'd1, 0, 0, 0, 2'd2, 0, 3'd7, 1, 0));
        wait_cycles(4);
        axi_read(REG_STATUS, rd);
        check_eq(rd[7:4],   4'h0,   "Sub-Step 2: q_async == 0");
        check_eq(rd[18:16], 3'b100, "Sub-Step 2: tpd_pending == 100");

        axi_write(REG_CTRL, ctrl_word(0, 2'd1, 0, 0, 0, 2'd2, 0, 3'd7, 1, 0));
        wait_cycles(4);
        axi_read(REG_STATUS, rd);
        check_eq(rd[7:4],   4'h8,   "Sub-Step 3: q_async == 8");
        check_eq(rd[13],    1'b0,   "Sub-Step 3: ripple_busy == 0");

        $display("=== 6. Overrun Detection (Clock Faster Than tpd) ===");
        axi_write(REG_LOAD, 32'h0000_0017); // 0111
        wait_cycles(2);
        // Fire 3 rapid steps with tpd_sel=6 (16 cyc/stage) -> stage 0 drops carry
        axi_write(REG_CTRL, ctrl_word(0, 2'd3, 1, 0, 0, 2'd2, 0, 3'd6, 0, 0));
        axi_write(REG_CTRL, ctrl_word(0, 2'd3, 1, 0, 0, 2'd2, 0, 3'd6, 0, 0));
        axi_write(REG_CTRL, ctrl_word(0, 2'd3, 1, 0, 0, 2'd2, 0, 3'd6, 0, 0));
        wait_cycles(4);
        axi_read(REG_STATUS, rd);
        check_eq(rd[15], 1'b1, "Overrun flag asserted");
        axi_read(REG_OVERRUN_CNT, rd);
        check_eq(rd > 32'd0, 1'b1, "Overrun counter > 0");

        $display("=== 7. Modes, Preset/Clear, Soft-Reset & Auto-Clock ===");
        axi_write(REG_LOAD, 32'h0000_0020); // preset_all -> 0xF
        wait_cycles(3);
        axi_read(REG_STATUS, rd);
        check_eq(rd[7:0], 8'hFF, "PRESET_ALL -> sync=F, async=F");

        axi_write(REG_LOAD, 32'h0000_0040); // clear_all -> 0x0
        wait_cycles(3);
        axi_read(REG_STATUS, rd);
        check_eq(rd[7:0], 8'h00, "CLEAR_ALL -> sync=0, async=0");

        // SYNC-only mode: async stays at 0
        axi_write(REG_CTRL, ctrl_word(0, 2'd3, 1, 0, 0, 2'd0, 0, 3'd0, 0, 0));
        wait_cycles(4);
        axi_read(REG_STATUS, rd);
        check_eq(rd[3:0], 4'h1, "SYNC-only: q_sync == 1");
        check_eq(rd[7:4], 4'h0, "SYNC-only: q_async stays 0");

        // Soft reset + Auto-clock at speed_sel=3 (8 cyc/step in SIM_MODE)
        axi_write(REG_CTRL, ctrl_word(0, 2'd3, 0, 1, 0, 2'd2, 0, 3'd0, 0, 0));
        wait_cycles(3);
        axi_write(REG_CTRL, ctrl_word(1, 2'd3, 0, 0, 0, 2'd2, 0, 3'd0, 0, 0));
        wait_cycles(36);
        axi_write(REG_CTRL, ctrl_word(0, 2'd3, 0, 0, 0, 2'd2, 0, 3'd0, 0, 0));
        wait_cycles(10);
        axi_read(REG_CLK_CNT, rd);
        check_eq(rd >= 32'd3, 1'b1, "Auto-clock executed >= 3 edges");
        axi_read(REG_STATUS, rd);
        check_eq(rd[3:0], rd[7:4], "Auto-clock COMPARE: q_sync == q_async");

        $display("========================================");
        $display("SUMMARY: %0d passed, %0d failed", pass_cnt, fail_cnt);
        $display("========================================");
        if (fail_cnt != 0) $fatal(1, "Testbench failed!");
        $finish;
    end
endmodule
