`timescale 1ns / 1ps

module axi_jk_flipflop #(
    parameter integer C_S_AXI_DATA_WIDTH = 32,
    parameter integer C_S_AXI_ADDR_WIDTH = 5,
    parameter integer SIM_MODE           = 0   // 1 = kurze Teilerperioden fuer Testbench
) (
    input  wire                              S_AXI_ACLK,
    input  wire                              S_AXI_ARESETN,
    input  wire [C_S_AXI_ADDR_WIDTH-1:0]     S_AXI_AWADDR,
    input  wire [2:0]                        S_AXI_AWPROT,
    input  wire                              S_AXI_AWVALID,
    output wire                              S_AXI_AWREADY,
    input  wire [C_S_AXI_DATA_WIDTH-1:0]     S_AXI_WDATA,
    input  wire [(C_S_AXI_DATA_WIDTH/8)-1:0] S_AXI_WSTRB,
    input  wire                              S_AXI_WVALID,
    output wire                              S_AXI_WREADY,
    output wire [1:0]                        S_AXI_BRESP,
    output wire                              S_AXI_BVALID,
    input  wire                              S_AXI_BREADY,
    input  wire [C_S_AXI_ADDR_WIDTH-1:0]     S_AXI_ARADDR,
    input  wire [2:0]                        S_AXI_ARPROT,
    input  wire                              S_AXI_ARVALID,
    output wire                              S_AXI_ARREADY,
    output wire [C_S_AXI_DATA_WIDTH-1:0]     S_AXI_RDATA,
    output wire [1:0]                        S_AXI_RRESP,
    output wire                              S_AXI_RVALID,
    input  wire                              S_AXI_RREADY
);

    localparam [31:0] HW_VERSION = 32'h1501_0001;

    // AXI4-Lite Handshake-Register
    reg [C_S_AXI_ADDR_WIDTH-1:0] axi_awaddr;
    reg                          axi_awready;
    reg                          axi_wready;
    reg [1:0]                    axi_bresp;
    reg                          axi_bvalid;
    reg [C_S_AXI_ADDR_WIDTH-1:0] axi_araddr;
    reg                          axi_arready;
    reg [C_S_AXI_DATA_WIDTH-1:0] axi_rdata;
    reg [1:0]                    axi_rresp;
    reg                          axi_rvalid;
    reg                          aw_en;

    assign S_AXI_AWREADY = axi_awready;
    assign S_AXI_WREADY  = axi_wready;
    assign S_AXI_BRESP   = axi_bresp;
    assign S_AXI_BVALID  = axi_bvalid;
    assign S_AXI_ARREADY = axi_arready;
    assign S_AXI_RDATA   = axi_rdata;
    assign S_AXI_RRESP   = axi_rresp;
    assign S_AXI_RVALID  = axi_rvalid;

    wire slv_reg_wren = axi_wready && S_AXI_WVALID && axi_awready && S_AXI_AWVALID;
    wire slv_reg_rden = axi_arready && S_AXI_ARVALID && ~axi_rvalid;

    // Steuer- und Eingangsregister
    reg        reg_enable;
    reg  [1:0] reg_speed_sel;
    reg        step_pulse;
    reg        soft_reset_pulse;
    reg        clear_cnt_pulse;
    reg        speed_changed_pulse;

    reg        reg_j;
    reg        reg_k;
    reg        reg_preset;
    reg        reg_clear;
    reg        reg_manual_clk;
    reg        manual_clk_d;

    // Taktteiler (100 MHz -> 0.5 / 1 / 2 / 5 Hz; im SIM_MODE: 64 / 32 / 16 / 8 Takte)
    reg [27:0] div_cnt;
    reg [27:0] div_period;
    reg [27:0] div_half;
    reg        auto_ce;

    always @(*) begin
        if (SIM_MODE != 0) begin
            case (reg_speed_sel)
                2'd0: begin div_period = 28'd64; div_half = 28'd32; end
                2'd1: begin div_period = 28'd32; div_half = 28'd16; end
                2'd2: begin div_period = 28'd16; div_half = 28'd8;  end
                2'd3: begin div_period = 28'd8;  div_half = 28'd4;  end
            endcase
        end else begin
            case (reg_speed_sel)
                2'd0: begin div_period = 28'd200_000_000; div_half = 28'd100_000_000; end // 0.5 Hz
                2'd1: begin div_period = 28'd100_000_000; div_half = 28'd50_000_000;  end // 1.0 Hz
                2'd2: begin div_period = 28'd50_000_000;  div_half = 28'd25_000_000;  end // 2.0 Hz
                2'd3: begin div_period = 28'd20_000_000;  div_half = 28'd10_000_000;  end // 5.0 Hz
            endcase
        end
    end

    // Rechteck-Taktpegel im Auto-Modus: 0 in der ersten Haelfte, 1 ab div_half
    wire auto_clk_vis    = reg_enable && (div_cnt >= div_half);
    wire manual_clk_rise = (~reg_enable) && reg_manual_clk && (~manual_clk_d);
    wire jk_clk_ce       = reg_enable ? auto_ce : (step_pulse | manual_clk_rise);
    wire clk_vis         = reg_enable ? auto_clk_vis : reg_manual_clk;
    wire core_rst_n      = S_AXI_ARESETN & (~soft_reset_pulse);

    // Core-Signale & Statistikzaehler
    wire       ff_q;
    wire       ff_qn;
    wire       ff_q_prev;
    wire       ff_invalid;
    wire       ff_toggled;
    wire [2:0] ff_last_op;
    wire [2:0] ff_next_op;
    wire       ff_q_next_preview;
    wire       ff_q_changed_pulse;
    wire       ff_event_pulse;

    reg [31:0] clk_cnt;
    reg [31:0] toggle_cnt;
    reg [15:0] event_seq;

    jk_flipflop_core u_jk_core (
        .clk             (S_AXI_ACLK),
        .rst_n           (core_rst_n),
        .clk_ce          (jk_clk_ce),
        .j               (reg_j),
        .k               (reg_k),
        .preset          (reg_preset),
        .clear           (reg_clear),
        .q               (ff_q),
        .q_n             (ff_qn),
        .q_prev          (ff_q_prev),
        .invalid         (ff_invalid),
        .toggled         (ff_toggled),
        .last_op         (ff_last_op),
        .next_op         (ff_next_op),
        .q_next_preview  (ff_q_next_preview),
        .q_changed_pulse (ff_q_changed_pulse),
        .event_pulse     (ff_event_pulse)
    );

    // AXI Write Address Channel
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            axi_awready <= 1'b0;
            aw_en       <= 1'b1;
            axi_awaddr  <= {C_S_AXI_ADDR_WIDTH{1'b0}};
        end else begin
            if (~axi_awready && S_AXI_AWVALID && S_AXI_WVALID && aw_en) begin
                axi_awready <= 1'b1;
                aw_en       <= 1'b0;
                axi_awaddr  <= S_AXI_AWADDR;
            end else if (S_AXI_BREADY && axi_bvalid) begin
                aw_en       <= 1'b1;
                axi_awready <= 1'b0;
            end else begin
                axi_awready <= 1'b0;
            end
        end
    end

    // AXI Write Data Channel
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            axi_wready <= 1'b0;
        end else begin
            if (~axi_wready && S_AXI_WVALID && S_AXI_AWVALID && aw_en) begin
                axi_wready <= 1'b1;
            end else begin
                axi_wready <= 1'b0;
            end
        end
    end

    // AXI Write Response Channel
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            axi_bvalid <= 1'b0;
            axi_bresp  <= 2'b00;
        end else begin
            if (axi_awready && S_AXI_AWVALID && ~axi_bvalid && axi_wready && S_AXI_WVALID) begin
                axi_bvalid <= 1'b1;
                axi_bresp  <= 2'b00;
            end else if (S_AXI_BREADY && axi_bvalid) begin
                axi_bvalid <= 1'b0;
            end
        end
    end

    // Register-Schreiblogik (inkl. Auto-Clear-Impulse)
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            reg_enable          <= 1'b0;
            reg_speed_sel       <= 2'd1; // Default: 1 Hz
            step_pulse          <= 1'b0;
            soft_reset_pulse    <= 1'b0;
            clear_cnt_pulse     <= 1'b0;
            speed_changed_pulse <= 1'b0;
            reg_j               <= 1'b0;
            reg_k               <= 1'b0;
            reg_preset          <= 1'b0;
            reg_clear           <= 1'b0;
            reg_manual_clk      <= 1'b0;
            manual_clk_d        <= 1'b0;
        end else begin
            step_pulse          <= 1'b0;
            soft_reset_pulse    <= 1'b0;
            clear_cnt_pulse     <= 1'b0;
            speed_changed_pulse <= 1'b0;
            manual_clk_d        <= reg_manual_clk;

            if (slv_reg_wren && S_AXI_WSTRB[0]) begin
                case (axi_awaddr[4:2])
                    3'h0: begin // REG_CTRL (0x00)
                        if (S_AXI_WDATA[4]) begin
                            // Soft-Reset setzt FF, Eingaenge und Auto-Takt zurueck
                            soft_reset_pulse <= 1'b1;
                            reg_enable       <= 1'b0;
                            reg_j            <= 1'b0;
                            reg_k            <= 1'b0;
                            reg_preset       <= 1'b0;
                            reg_clear        <= 1'b0;
                            reg_manual_clk   <= 1'b0;
                            manual_clk_d     <= 1'b0;
                        end else begin
                            reg_enable <= S_AXI_WDATA[0];
                            if (S_AXI_WDATA[2:1] != reg_speed_sel) begin
                                speed_changed_pulse <= 1'b1;
                            end
                            reg_speed_sel   <= S_AXI_WDATA[2:1];
                            step_pulse      <= S_AXI_WDATA[3] & (~S_AXI_WDATA[0]);
                            clear_cnt_pulse <= S_AXI_WDATA[5];
                        end
                    end
                    3'h1: begin // REG_INPUTS (0x04)
                        reg_j          <= S_AXI_WDATA[0];
                        reg_k          <= S_AXI_WDATA[1];
                        reg_preset     <= S_AXI_WDATA[2];
                        reg_clear      <= S_AXI_WDATA[3];
                        reg_manual_clk <= S_AXI_WDATA[4];
                    end
                    default: begin
                        // Read-Only-Register ignorieren
                    end
                endcase
            end
        end
    end

    // Taktteiler-Logik fuer Auto-Takt
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN || soft_reset_pulse || !reg_enable || speed_changed_pulse) begin
            div_cnt <= 28'd0;
            auto_ce <= 1'b0;
        end else begin
            // 1-Takt-Puls genau auf der steigenden Flanke (Uebergang zu div_half)
            auto_ce <= (div_cnt == (div_half - 28'd1));
            if (div_cnt >= (div_period - 28'd1)) begin
                div_cnt <= 28'd0;
            end else begin
                div_cnt <= div_cnt + 28'd1;
            end
        end
    end

    // Ereignis-, Takt- und Toggle-Zaehler
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN || soft_reset_pulse || clear_cnt_pulse) begin
            clk_cnt    <= 32'd0;
            toggle_cnt <= 32'd0;
            event_seq  <= 16'd0;
        end else begin
            if (jk_clk_ce) begin
                clk_cnt <= clk_cnt + 32'd1;
            end
            if (ff_q_changed_pulse) begin
                toggle_cnt <= toggle_cnt + 32'd1;
            end
            if (ff_event_pulse) begin
                event_seq <= event_seq + 16'd1;
            end
        end
    end

    // AXI Read Address Channel
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            axi_arready <= 1'b0;
            axi_araddr  <= {C_S_AXI_ADDR_WIDTH{1'b0}};
        end else begin
            if (~axi_arready && S_AXI_ARVALID) begin
                axi_arready <= 1'b1;
                axi_araddr  <= S_AXI_ARADDR;
            end else begin
                axi_arready <= 1'b0;
            end
        end
    end

    // AXI Read Data Channel
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            axi_rvalid <= 1'b0;
            axi_rresp  <= 2'b00;
            axi_rdata  <= 32'd0;
        end else begin
            if (slv_reg_rden) begin
                axi_rvalid <= 1'b1;
                axi_rresp  <= 2'b00;
                case (axi_araddr[4:2])
                    3'h0: axi_rdata <= {29'd0, reg_speed_sel, reg_enable};
                    3'h1: axi_rdata <= {27'd0, reg_manual_clk, reg_clear, reg_preset, reg_k, reg_j};
                    3'h2: axi_rdata <= {
                        event_seq,         // [31:16]
                        3'b000,            // [15:13]
                        ff_q_next_preview, // [12]
                        ff_next_op,        // [11:9]
                        ff_last_op,        // [8:6]
                        ff_toggled,        // [5]
                        ff_invalid,        // [4]
                        clk_vis,           // [3]
                        ff_q_prev,         // [2]
                        ff_qn,             // [1]
                        ff_q               // [0]
                    };
                    3'h3: axi_rdata <= clk_cnt;
                    3'h4: axi_rdata <= toggle_cnt;
                    3'h5: axi_rdata <= {4'b0000, div_cnt};
                    3'h6: axi_rdata <= HW_VERSION;
                    default: axi_rdata <= 32'd0;
                endcase
            end else if (axi_rvalid && S_AXI_RREADY) begin
                axi_rvalid <= 1'b0;
            end
        end
    end

endmodule
