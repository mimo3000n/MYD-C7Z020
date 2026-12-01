`timescale 1ns / 1ps

module tb_d_flipflop;
    reg         clk;
    reg         rst_n;
    reg         soft_reset;
    reg         clear_cnt;
    reg         step_clk;
    reg         bounce_trig;
    reg  [1:0]  mode;
    reg  [1:0]  viol_policy;
    reg         async_rst_sel;
    reg         ce_en;
    reg         d_in;
    reg         en_in;
    reg         rst_in;
    reg         bounce_target;
    reg  [3:0]  setup_win;
    reg  [3:0]  hold_win;

    wire        q;
    wire        q_n;
    wire        master_q;
    wire        slave_q;
    wire        viol_flag;
    wire        cdc_flag;
    wire        changed;
    wire [31:0] viol_cnt;
    wire [31:0] cdc_cnt;
    wire [31:0] change_cnt;
    wire [15:0] status_word;

    reg  [15:0] event_seq;
    wire        evt_wr_en;
    wire [31:0] evt_wr_data;
    wire [31:0] evt_time_now;
    wire [31:0] evt_head_ts;
    wire [31:0] evt_head_data;
    wire [6:0]  evt_count;
    wire        evt_overflow;
    wire [15:0] evt_dropped;
    reg         evt_pop_en;
    reg         evt_clr_log;

    integer pass_cnt = 0;
    integer fail_cnt = 0;

    d_flipflop_core #(.SIM_MODE(1)) u_core (
        .clk(clk),
        .rst_n(rst_n),
        .soft_reset(soft_reset),
        .clear_cnt(clear_cnt),
        .step_clk(step_clk),
        .bounce_trig(bounce_trig),
        .mode(mode),
        .viol_policy(viol_policy),
        .async_rst_sel(async_rst_sel),
        .ce_en(ce_en),
        .d_in(d_in),
        .en_in(en_in),
        .rst_in(rst_in),
        .bounce_target(bounce_target),
        .setup_win(setup_win),
        .hold_win(hold_win),
        .q(q),
        .q_n(q_n),
        .master_q(master_q),
        .slave_q(slave_q),
        .viol_flag(viol_flag),
        .cdc_flag(cdc_flag),
        .changed(changed),
        .viol_cnt(viol_cnt),
        .cdc_cnt(cdc_cnt),
        .change_cnt(change_cnt),
        .status_word(status_word)
    );

    evt_detect u_evt_detect (
        .clk(clk),
        .rst_n(rst_n),
        .arm_in(rst_n && !soft_reset),
        .status_16(status_word),
        .event_seq(event_seq),
        .wr_en(evt_wr_en),
        .wr_data(evt_wr_data)
    );

    evt_log #(
        .TS_W(32),
        .DATA_W(32),
        .DEPTH(64),
        .DROP_W(16),
        .ASYNC_RST(0)
    ) u_evt_log (
        .clk(clk),
        .rst_n(rst_n && !soft_reset),
        .wr_en(evt_wr_en),
        .wr_data(evt_wr_data),
        .pop_en(evt_pop_en),
        .clr_log(evt_clr_log),
        .time_now(evt_time_now),
        .head_ts(evt_head_ts),
        .head_data(evt_head_data),
        .count(evt_count),
        .overflow(evt_overflow),
        .dropped_cnt(evt_dropped)
    );

    always #5 clk = ~clk;

    always @(posedge clk) begin
        if (!rst_n) begin
            event_seq <= 16'd0;
        end else if (evt_wr_en) begin
            event_seq <= event_seq + 16'd1;
        end
    end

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

    task tick;
        input integer n;
        integer k;
        begin
            for (k = 0; k < n; k = k + 1) begin
                @(posedge clk);
                #1;
            end
        end
    endtask

    task pulse_clear;
        begin
            clear_cnt = 1'b1;
            tick(1);
            clear_cnt = 1'b0;
            tick(1);
        end
    endtask

    initial begin
        clk           = 1'b0;
        rst_n         = 1'b0;
        soft_reset    = 1'b0;
        clear_cnt     = 1'b0;
        step_clk      = 1'b0;
        bounce_trig   = 1'b0;
        mode          = 2'd0;
        viol_policy   = 2'd0;
        async_rst_sel = 1'b0;
        ce_en         = 1'b0;
        d_in          = 1'b0;
        en_in         = 1'b0;
        rst_in        = 1'b0;
        bounce_target = 1'b0;
        setup_win     = 4'd0;
        hold_win      = 4'd0;
        evt_pop_en    = 1'b0;
        evt_clr_log   = 1'b0;

        tick(3);
        rst_n = 1'b1;
        tick(4);
        check_cond(q === 1'b0 && q_n === 1'b1, "Reset clears Q=0 and sets Q_N=1");

        // Test 1: Modus 0 (D-Latch transparent mit en_in + Bounce)
        mode = 2'd0;
        en_in = 1'b1;
        d_in = 1'b1;
        tick(3);
        check_cond(q === 1'b1 && q_n === 1'b0, "Mode 0 D-Latch passes D=1 when EN=1");

        en_in = 1'b0;
        d_in = 1'b0;
        tick(3);
        check_cond(q === 1'b1, "Mode 0 D-Latch holds Q=1 when EN=0");

        bounce_target = 1'b0;
        bounce_trig = 1'b1;
        tick(1);
        bounce_trig = 1'b0;
        tick(40);
        check_cond(change_cnt >= 32'd2, "Mode 0 bounce burst toggles Q and increments change_cnt");

        // Test 2: Modus 1 (Master-Slave)
        pulse_clear();
        mode = 2'd1;
        ce_en = 1'b0;
        en_in = 1'b0;
        d_in = 1'b1;
        tick(4);
        check_cond(master_q === 1'b1 && q === 1'b0, "Mode 1 Master captures D=1 while transparent phase active");

        en_in = 1'b1;
        tick(18);
        check_cond(q === 1'b1 && slave_q === 1'b1, "Mode 1 transfers master_q to slave_q and Q");

        // Test 3: Setup/Hold Verletzung und viol_policy
        pulse_clear();
        mode = 2'd2;
        ce_en = 1'b1;
        en_in = 1'b1;
        setup_win = 4'd6;
        hold_win = 4'd6;
        viol_policy = 2'd2;
        d_in = 1'b0;
        tick(4);
        d_in = 1'b1;
        tick(4);
        d_in = 1'b0;
        tick(4);
        check_cond(viol_flag === 1'b1 && viol_cnt >= 32'd1, "Setup/Hold window detects violation and increments viol_cnt");

        // Test 4: Modus 3 Sync vs. Async Reset (FDRE vs. FDCE)
        pulse_clear();
        mode = 2'd3;
        async_rst_sel = 1'b1;
        d_in = 1'b1;
        en_in = 1'b1;
        tick(5);
        rst_in = 1'b1;
        tick(3);
        check_cond(q === 1'b0, "Mode 3 async reset clears Q");
        rst_in = 1'b0;
        tick(3);

        // Test 5: CDC-Ereigniszaehler und evt_log FIFO
        check_cond(cdc_cnt >= 32'd1, "2-FF CDC synchronizer increments cdc_cnt");
        check_cond(evt_count > 7'd0 && evt_time_now > 32'd0, "evt_log recorded state transitions and advanced time_now");

        evt_pop_en = 1'b1;
        tick(1);
        evt_pop_en = 1'b0;
        tick(1);
        check_cond(evt_head_ts !== 32'hxxxx_xxxx && evt_head_data !== 32'hxxxx_xxxx, "evt_log provides valid head_ts and head_data");

        $display("Summary: %0d/%0d passed (failed=%0d)", pass_cnt + fail_cnt, pass_cnt + fail_cnt, fail_cnt);
        if (fail_cnt != 0) begin
            $fatal(1, "Simulation failed with %0d errors", fail_cnt);
        end
        $finish;
    end
endmodule
