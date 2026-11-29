`timescale 1ns / 1ps

module jk_flipflop_core (
    input  wire       clk,             // 100 MHz Systemtakt
    input  wire       rst_n,           // Synchroner Active-Low-Reset
    input  wire       clk_ce,          // 1-Takt-Strobe fuer steigende JK-Taktflanke
    input  wire       j,               // J-Eingang (Active-High)
    input  wire       k,               // K-Eingang (Active-High)
    input  wire       preset,          // Vorrang-PRESET (Active-High -> Q=1, /Q=0)
    input  wire       clear,           // Vorrang-CLEAR  (Active-High -> Q=0, /Q=1)
    output wire       q,               // Ausgang Q
    output wire       q_n,             // Ausgang /Q (bei preset&clear gleichzeitig 1)
    output reg        q_prev,          // Q vor dem letzten Ereignis
    output wire       invalid,         // 1 bei verbotenem Zustand (preset & clear)
    output reg        toggled,         // 1 falls letztes Ereignis Q geaendert hat
    output reg  [2:0] last_op,         // Code der zuletzt ausgefuehrten Operation
    output reg  [2:0] next_op,         // Kombinatorische Vorschau (Wahrheitstabelle)
    output reg        q_next_preview,  // Kombinatorische Vorschau Q(n+1)
    output wire       q_changed_pulse, // 1-Takt-Puls bei echtem Wechsel von Q
    output wire       event_pulse      // 1-Takt-Puls bei CLK-Flanke oder PRE/CLR-Wechsel
);

    localparam [2:0] OP_HOLD    = 3'd0;
    localparam [2:0] OP_RESET   = 3'd1;
    localparam [2:0] OP_SET     = 3'd2;
    localparam [2:0] OP_TOGGLE  = 3'd3;
    localparam [2:0] OP_PRESET  = 3'd4;
    localparam [2:0] OP_CLEAR   = 3'd5;
    localparam [2:0] OP_INVALID = 3'd6;
    localparam [2:0] OP_INIT    = 3'd7;

    reg q_reg;
    reg qn_reg;
    reg prev_preset;
    reg prev_clear;
    reg q_changed_reg;
    reg event_pulse_reg;

    // Charakteristische Gleichung des JK-Flip-Flops: Q_next = (J & ~Q) | (~K & Q)
    wire jk_next_q = (j & ~q_reg) | (~k & q_reg);
    wire async_ctrl_changed = (preset != prev_preset) || (clear != prev_clear);

    assign q               = q_reg;
    assign q_n             = qn_reg;
    assign invalid         = preset & clear;
    assign q_changed_pulse = q_changed_reg;
    assign event_pulse     = event_pulse_reg;

    // Kombinatorische Vorschau fuer Live-Wahrheitstabelle und Schaltbild
    always @(*) begin
        if (preset && clear) begin
            next_op        = OP_INVALID;
            q_next_preview = 1'b1;
        end else if (preset) begin
            next_op        = OP_PRESET;
            q_next_preview = 1'b1;
        end else if (clear) begin
            next_op        = OP_CLEAR;
            q_next_preview = 1'b0;
        end else begin
            case ({j, k})
                2'b00: next_op = OP_HOLD;
                2'b01: next_op = OP_RESET;
                2'b10: next_op = OP_SET;
                2'b11: next_op = OP_TOGGLE;
            endcase
            q_next_preview = jk_next_q;
        end
    end

    // Synchronisierte Zustandslogik mit sofortigem PRESET/CLEAR-Vorrang
    always @(posedge clk) begin
        if (!rst_n) begin
            q_reg           <= 1'b0;
            qn_reg          <= 1'b1;
            q_prev          <= 1'b0;
            toggled         <= 1'b0;
            last_op         <= OP_INIT;
            prev_preset     <= 1'b0;
            prev_clear      <= 1'b0;
            q_changed_reg   <= 1'b0;
            event_pulse_reg <= 1'b0;
        end else begin
            prev_preset     <= preset;
            prev_clear      <= clear;
            q_changed_reg   <= 1'b0;
            event_pulse_reg <= 1'b0;

            if (preset && clear) begin
                if ((q_reg != 1'b1) || (qn_reg != 1'b1) || (last_op != OP_INVALID) || async_ctrl_changed) begin
                    q_prev          <= q_reg;
                    toggled         <= (q_reg != 1'b1);
                    q_changed_reg   <= (q_reg != 1'b1);
                    q_reg           <= 1'b1;
                    qn_reg          <= 1'b1;
                    last_op         <= OP_INVALID;
                    event_pulse_reg <= 1'b1;
                end
            end else if (preset) begin
                if ((q_reg != 1'b1) || (qn_reg != 1'b0) || (last_op != OP_PRESET) || async_ctrl_changed) begin
                    q_prev          <= q_reg;
                    toggled         <= (q_reg != 1'b1);
                    q_changed_reg   <= (q_reg != 1'b1);
                    q_reg           <= 1'b1;
                    qn_reg          <= 1'b0;
                    last_op         <= OP_PRESET;
                    event_pulse_reg <= 1'b1;
                end
            end else if (clear) begin
                if ((q_reg != 1'b0) || (qn_reg != 1'b1) || (last_op != OP_CLEAR) || async_ctrl_changed) begin
                    q_prev          <= q_reg;
                    toggled         <= (q_reg != 1'b0);
                    q_changed_reg   <= (q_reg != 1'b0);
                    q_reg           <= 1'b0;
                    qn_reg          <= 1'b1;
                    last_op         <= OP_CLEAR;
                    event_pulse_reg <= 1'b1;
                end
            end else begin
                if (clk_ce) begin
                    q_prev          <= q_reg;
                    q_reg           <= jk_next_q;
                    qn_reg          <= ~jk_next_q;
                    toggled         <= (jk_next_q != q_reg);
                    q_changed_reg   <= (jk_next_q != q_reg);
                    last_op         <= {1'b0, j, k};
                    event_pulse_reg <= 1'b1;
                end else if (q_reg == qn_reg) begin
                    // Deterministische Aufloesung beim gleichzeitigen Verlassen von INVALID
                    qn_reg          <= ~q_reg;
                    event_pulse_reg <= 1'b1;
                end else if (async_ctrl_changed) begin
                    // Loslassen von PRESET/CLEAR fuer die Waveform protokollieren
                    event_pulse_reg <= 1'b1;
                end
            end
        end
    end

endmodule
