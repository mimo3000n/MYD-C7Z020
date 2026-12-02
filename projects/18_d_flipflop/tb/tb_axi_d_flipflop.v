`timescale 1ns / 1ps

module tb_axi_d_flipflop;
    localparam integer ADDR_W = 6;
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
    reg  [31:0]         cdc_before_rst;
    reg  [31:0]         st_before;
    integer             ovf_i;
    reg  [31:0]         cdc_after_rst;
    integer             pass_cnt = 0;
    integer             fail_cnt = 0;

    axi_d_flipflop #(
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

        // 1. HW-Versionsregister (0x18) lesen und Zähler löschen (0x00 bit7)
        axi_read(6'h18, rd_val);
        check_cond(rd_val[31:24] == 8'h18, "AXI version register returns project word");
        axi_write(6'h00, 32'h0000_0080, 4'hF);
        wait_clks(3);

        // 2. Modus 2 (FDRE): D=1, CE=1 (0x00 bit5), Step-Clk (0x00 bit8)
        axi_write(6'h04, 32'h0000_0001, 4'hF); // d_in=1
        axi_write(6'h00, 32'h0000_0022, 4'hF); // mode=2, ce_en=1
        wait_clks(4);
        axi_write(6'h00, 32'h0000_0122, 4'hF); // step_clk=1
        wait_clks(4);
        axi_read(6'h08, rd_val);
        check_cond(rd_val[0] === 1'b1, "AXI mode 2 step_clk latches Q=1");
        st_before = rd_val;
        axi_write(6'h04, 32'h0000_0000, 4'hF); // d_in=0 -> cdc_tgl kippt
        wait_clks(4);
        axi_read(6'h08, rd_val);
        check_cond(rd_val[10] === ~st_before[10] && rd_val[9] === st_before[9] && rd_val[15:11] == 5'd0,
                   "AXI STATUS[10] cdc_tgl kippt bei d_in-Wechsel, [9] viol_tgl bleibt");

        // 3. Modus 3 (FDCE async reset): async_rst_sel=1 (bit4), mode=3 (bits1:0)
        axi_read(6'h10, cdc_before_rst);
        axi_write(6'h00, 32'h0000_0013, 4'hF); // mode=3, async_rst_sel=1
        axi_write(6'h04, 32'h0000_0005, 4'hF); // rst_in=1, d_in=1
        wait_clks(5);
        axi_read(6'h08, rd_val);
        check_cond(rd_val[0] === 1'b0, "AXI mode 3 async reset clears Q=0");
        axi_read(6'h10, cdc_after_rst);
        check_cond(cdc_after_rst >= cdc_before_rst, "AXI mode 3 async reset preserves cdc_cnt");

        // 4. Event-FIFO prüfen und poppen (0x20 count, 0x2C pop=1)
        axi_read(6'h20, rd_val);
        check_cond(rd_val[6:0] > 7'd0, "AXI event log FIFO holds recorded events");
        axi_write(6'h2C, 32'h0000_0001, 4'hF);
        wait_clks(3);
        axi_read(6'h24, rd_val);
        check_cond(rd_val !== 32'hxxxx_xxxx, "AXI event log head timestamp readable after pop");

        // 4b. FIFO-Ueberlauf: EVT_STATUS im common-Layout ([6:0] count, [15] overflow, [31:16] dropped)
        for (ovf_i = 0; ovf_i < 80; ovf_i = ovf_i + 1) begin
            axi_write(6'h04, {31'd0, ovf_i[0]}, 4'hF);  // d_in kippt -> je Wechsel mind. ein Event
            wait_clks(2);
        end
        axi_read(6'h20, rd_val);
        check_cond(rd_val[6:0] == 7'd64 && rd_val[15] === 1'b1 && rd_val[14:7] == 8'd0 && rd_val[31:16] > 16'd0,
                   "AXI EVT_STATUS: Ueberlauf auf Bit 15, count=64, dropped>0");
        axi_write(6'h2C, 32'h0000_0002, 4'hF);  // clr_log
        wait_clks(3);
        axi_read(6'h20, rd_val);
        check_cond(rd_val[15:0] == 16'd0 && rd_val[31:16] == 16'd0, "AXI EVT_STATUS: clr_log setzt count/overflow/dropped zurueck");

        // 5. Stimulus (0x34 REG_STIM / 0x38 REG_STIM_RES): Modus 2, CE=1, Setup 4 / Hold 3
        axi_write(6'h04, 32'h0000_0340, 4'hF); // D=0, RST=0, setup 4, hold 3
        axi_write(6'h00, 32'h0000_0022, 4'hF); // mode 2, ce_en=1
        wait_clks(4);
        axi_write(6'h34, 32'h0000_03FE, 4'hF); // offset -2, D-Ziel 1, arm
        wait_clks(80);
        axi_read(6'h38, rd_val);
        check_cond(rd_val[0] && !rd_val[1] && rd_val[2] && !rd_val[3] && rd_val[15:8] == 8'hFE,
                   "AXI REG_STIM offset -2: done, Setup-Verletzung");
        axi_write(6'h34, 32'h0000_0306, 4'hF); // offset +6, D-Ziel 1, arm
        wait_clks(90);
        axi_read(6'h38, rd_val);
        check_cond(rd_val[0] && !rd_val[2] && !rd_val[3] && rd_val[4] == 1'b0,
                   "AXI REG_STIM offset +6: keine Verletzung, Q = alter Wert 0");
        axi_read(6'h34, rd_val);
        check_cond(rd_val[9:0] == 10'h106, "AXI REG_STIM liest offset/D zurueck, arm liest 0");

        $display("Summary: %0d/%0d passed (failed=%0d)", pass_cnt, pass_cnt + fail_cnt, fail_cnt);
        if (fail_cnt != 0) begin
            $fatal(1, "AXI simulation failed with %0d errors", fail_cnt);
        end
        $finish;
    end
endmodule
