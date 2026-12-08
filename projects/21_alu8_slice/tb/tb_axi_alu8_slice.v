`timescale 1ns / 1ps
// tb_axi_alu8_slice.v - Registerbank, Event-Log und BIST ueber AXI4-Lite
module tb_axi_alu8_slice;
    localparam integer ADDR_W = 7;
    localparam integer DATA_W = 32;
    localparam [6:0] R_CTRL = 7'h00, R_OPS = 7'h04, R_RES = 7'h08, R_FLG = 7'h0C,
                     R_STAT = 7'h10, R_STST = 7'h14, R_VER = 7'h18, R_EVST = 7'h20,
                     R_EVHD = 7'h28, R_EVCT = 7'h2C, R_ERR = 7'h34, R_FIN = 7'h38,
                     R_FOUT = 7'h3C, R_SIG = 7'h40, R_INJ = 7'h48, R_OPM = 7'h4C,
                     R_VEC = 7'h50;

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

    reg  [31:0]         v, v2, ev0;
    integer             pass_cnt = 0;
    integer             fail_cnt = 0;
    reg  [1023:0]       msg;

    axi_alu8_slice #(
        .C_S_AXI_DATA_WIDTH(DATA_W),
        .C_S_AXI_ADDR_WIDTH(ADDR_W)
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

    task st_run;   // Selbsttest starten und auf das Ende warten (busy direkt beobachtet)
        begin
            axi_write(R_CTRL, 32'h0000_0004, 4'b0001);
            wait_clks(2);
            while (dut.st_busy) wait_clks(256);
            wait_clks(2);
        end
    endtask

    task op_check;   // op_check A B OP CIN R FLAGS[7:0] TEXT
        input [7:0]   ta, tb_;
        input [3:0]   top;
        input         tc;
        input [7:0]   er, ef;
        input [511:0] t;
        begin
            axi_write(R_OPS, {11'd0, tc, top, tb_, ta}, 4'b0111);
            wait_clks(2);
            axi_read(R_RES, v);
            axi_read(R_FLG, v2);
            $sformat(msg, "%0s: R=%h FLAGS[7:0]=%h (ist %h/%h)", t, er, ef, v[7:0], v2[7:0]);
            check_cond(v[7:0] == er && v2[7:0] == ef, msg);
        end
    endtask

    initial begin
        aclk = 1'b0; aresetn = 1'b0;
        awaddr = 0; awprot = 0; awvalid = 0; wdata = 0; wstrb = 0; wvalid = 0; bready = 0;
        araddr = 0; arprot = 0; arvalid = 0; rready = 0;
        wait_clks(5);
        aresetn = 1'b1;
        wait_clks(5);

        axi_read(R_VER, v);
        check_cond(v[31:24] == 8'h21, "X1: VERSION[31:24] == 0x21");
        axi_read(R_OPM, v);
        check_cond(v == 32'h0000_FFFF, "X2: ST_OPMASK nach Reset = FFFF");

        axi_write(R_OPS, 32'h0003_0F3C, 4'b0111);
        axi_read(R_OPS, v);
        check_cond(v == 32'h0003_0F3C, "X3: OPERANDS lesen = schreiben");

        op_check(8'h3C, 8'h0F, 4'h0, 1'b0, 8'h4B, 8'hF0, "X4: ADD 3C+0F");
        axi_read(R_FLG, v);
        check_cond(v[8] == 1'b1, "X4: H = 1 (C+F laeuft ueber)");
        op_check(8'hFF, 8'h01, 4'h0, 1'b0, 8'h00, 8'hF6, "X5: ADD FF+01 Z C");
        op_check(8'h7F, 8'h01, 4'h0, 1'b0, 8'h80, 8'hF9, "X6: ADD 7F+01 N V");
        op_check(8'h00, 8'h01, 4'h2, 1'b0, 8'hFF, 8'hF8, "X7: SUB 00-01 N, C=0");
        op_check(8'hC0, 8'h00, 4'h8, 1'b0, 8'h80, 8'hEA, "X8: LSL C0 N C, upd E");
        op_check(8'h0F, 8'hF0, 4'h4, 1'b0, 8'h00, 8'hC4, "X9: AND 0F&F0 Z, upd C");

        axi_write(R_OPS, 32'h000D_0000, 4'b0100);   // nur Byte 2: OP = INC
        wait_clks(2);
        axi_read(R_OPS, v);
        axi_read(R_RES, v2);
        check_cond(v == 32'h000D_F00F && v2[7:0] == 8'h10, "X10: WSTRB nur Byte 2 -> A/B bleiben, INC 0F = 10");

        axi_read(R_EVST, ev0);
        axi_write(R_OPS, 32'h0000_0201, 4'b0111);   // ADD 01+02 = 03
        wait_clks(4);
        axi_read(R_EVST, v);
        check_cond(v[6:0] == ev0[6:0] + 7'd1, "X11: Operanden-Schreiben -> genau 1 Event");
        axi_write(R_EVCT, 32'h0000_0002, 4'b0001);  // Log leeren
        wait_clks(2);

        // ---- Selbsttest ueber AXI ----
        axi_write(R_OPS, 32'h0000_0F3C, 4'b0111);   // manuell: ADD 3C+0F = 4B
        wait_clks(2);
        axi_read(R_EVST, ev0);
        axi_write(R_OPM, 32'h0000_0001, 4'b0011);
        st_run;
        axi_read(R_STST, v);
        check_cond(v[3:0] == 4'b0110 && v[31:16] == 16'h0000, "X12: BIST ADD -> done, pass, err_map 0");
        axi_read(R_VEC, v);
        check_cond(v == 32'd131072, "X12: 131072 Vektoren");
        axi_read(R_SIG, v);
        $sformat(msg, "X12: Signatur ADD == Python 3E4876DC (ist %h)", v);
        check_cond(v == 32'h3E48_76DC, msg);
        axi_read(R_RES, v);
        check_cond(v[7:0] == 8'h4B, "X13: RESULT haelt den manuellen Stand (4B)");
        axi_read(R_EVST, v);
        check_cond(v[6:0] == ev0[6:0], "X13: keine Events waehrend des BIST");

        axi_write(R_INJ, 32'h0000_0001, 4'b0001);   // R0 stuck-at-0
        st_run;
        axi_read(R_ERR, v);
        $sformat(msg, "X14: Injektion R0 sa0 -> 65536 Fehler (ist %0d)", v);
        check_cond(v == 32'd65536, msg);
        axi_read(R_FIN, v);
        axi_read(R_FOUT, v2);
        check_cond(v == 32'h0000_0001 && v2 == 32'hF001_F000, "X14: FIRST_IN 000001, FIRST_OUT F001F000");
        axi_read(R_STST, v);
        check_cond(v[3:0] == 4'b0010 && v[31:16] == 16'h0001, "X14: done, kein pass, err_map 0001");
        axi_read(R_INJ, v);
        check_cond(v == 32'h0000_0001, "X14: ST_INJECT lesen = schreiben");

        axi_write(R_INJ, 32'h0000_0000, 4'b0001);
        axi_write(R_OPM, 32'h0000_FFFF, 4'b0011);
        axi_write(R_CTRL, 32'h0000_0004, 4'b0001);
        wait_clks(300);
        check_cond(dut.st_busy == 1'b1, "X15: BIST laeuft");
        axi_read(R_RES, v);
        check_cond(v[7:0] == 8'h4B, "X15: RESULT waehrend des BIST = manueller Stand (4B)");
        axi_write(R_CTRL, 32'h0000_0008, 4'b0001);
        wait_clks(4);
        axi_read(R_STST, v);
        check_cond(v[3:0] == 4'b1000, "X15: Abbruch -> aborted, nicht busy/done");

        axi_write(R_OPS, 32'h0002_0305, 4'b0111);   // SUB 05-03 = 02 nach dem BIST
        wait_clks(2);
        axi_read(R_RES, v);
        check_cond(v[7:0] == 8'h02, "X16: nach dem BIST rechnet der Kern wieder manuell");
        axi_read(R_STAT, v);
        check_cond(v[15:0] == {4'b0010, 4'h2, 8'h02}, "X16: STATUS = {flags, op, R}");

        axi_write(R_CTRL, 32'h0000_0001, 4'b0001);  // Soft-Reset
        wait_clks(4);
        axi_read(R_STST, v);
        check_cond(v[3:0] == 4'b0000, "X17: Soft-Reset loescht den BIST-Status");
        axi_read(R_OPS, v);
        check_cond(v == 32'h0002_0305, "X17: Soft-Reset laesst die Operanden stehen");

        $display("Summary: %0d/%0d passed (failed=%0d)", pass_cnt, pass_cnt + fail_cnt, fail_cnt);
        $finish;
    end
endmodule
