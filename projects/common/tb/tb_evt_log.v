`timescale 1ns / 1ps

// Zeitstempel-Semantik: Stimuli an negedge clk -> Eintrag an posedge k
// speichert time_now unmittelbar vor dieser steigenden Flanke.
module tb_evt_log;
    localparam integer CLK_HALF     = 5;
    localparam integer MAX_DEPTH    = 64;
    localparam integer RAND_SEED    = 32'h1702_0001;
    localparam integer MAX_FAIL_LOG = 20;

    reg clk, rst_n, wr_en, pop_en, clr_log;
    reg [23:0] stim_d24;
    reg [7:0]  stim_d8;

    wire [31:0] tn_ref, hts_ref, drop_ref;
    wire [23:0] hdata_ref;
    wire [6:0]  cnt_ref;
    wire        ovf_ref;

    wire [7:0]  tn_small, hts_small, hdata_small;
    wire [2:0]  cnt_small;
    wire        ovf_small;
    wire [3:0]  drop_small;

    wire [15:0] tn_odd, hts_odd;
    wire [7:0]  hdata_odd;
    wire [3:0]  cnt_odd;
    wire        ovf_odd;
    wire [31:0] drop_odd;

    wire [7:0]  tn_async, hts_async, hdata_async;
    wire [2:0]  cnt_async;
    wire        ovf_async;
    wire [3:0]  drop_async;
    wire [31:0] sw_ref, sw_small, sw_odd, sw_async;   // status_word (EVT_STATUS-Layout)

    evt_log #(.TS_W(32), .DATA_W(24), .DEPTH(64), .DROP_W(32), .ASYNC_RST(0)) u_ref (
        .clk(clk), .rst_n(rst_n), .wr_en(wr_en), .wr_data(stim_d24), .pop_en(pop_en), .clr_log(clr_log),
        .time_now(tn_ref), .head_ts(hts_ref), .head_data(hdata_ref), .count(cnt_ref), .overflow(ovf_ref), .dropped_cnt(drop_ref),
        .status_word(sw_ref)
    );
    evt_log #(.TS_W(8), .DATA_W(8), .DEPTH(4), .DROP_W(4), .ASYNC_RST(0)) u_small (
        .clk(clk), .rst_n(rst_n), .wr_en(wr_en), .wr_data(stim_d8), .pop_en(pop_en), .clr_log(clr_log),
        .time_now(tn_small), .head_ts(hts_small), .head_data(hdata_small), .count(cnt_small), .overflow(ovf_small), .dropped_cnt(drop_small),
        .status_word(sw_small)
    );
    evt_log #(.TS_W(16), .DATA_W(8), .DEPTH(6), .DROP_W(32), .ASYNC_RST(0)) u_odd (
        .clk(clk), .rst_n(rst_n), .wr_en(wr_en), .wr_data(stim_d8), .pop_en(pop_en), .clr_log(clr_log),
        .time_now(tn_odd), .head_ts(hts_odd), .head_data(hdata_odd), .count(cnt_odd), .overflow(ovf_odd), .dropped_cnt(drop_odd),
        .status_word(sw_odd)
    );
    evt_log #(.TS_W(8), .DATA_W(8), .DEPTH(4), .DROP_W(4), .ASYNC_RST(1)) u_async (
        .clk(clk), .rst_n(rst_n), .wr_en(wr_en), .wr_data(stim_d8), .pop_en(pop_en), .clr_log(clr_log),
        .time_now(tn_async), .head_ts(hts_async), .head_data(hdata_async), .count(cnt_async), .overflow(ovf_async), .dropped_cnt(drop_async),
        .status_word(sw_async)
    );

    reg [63:0] m_tick [0:3], prev_m_tick [0:3], m_drop [0:3], m_exp_ts [0:3], m_exp_dat [0:3];
    reg [63:0] m_q_ts [0:3][0:MAX_DEPTH-1], m_q_data [0:3][0:MAX_DEPTH-1];
    integer    m_head [0:3], m_tail [0:3], m_count [0:3];
    reg        m_ovf  [0:3];

    integer pass_cnt = 0, fail_cnt = 0, fail_logged = 0, check_id = 0, cyc_cnt = 0;
    integer cov_drop = 0, cov_sat = 0, cov_wr_pop_f = 0, cov_wrap = 0;

    function [63:0] mask_bits(input integer w, input [63:0] val);
        mask_bits = (w >= 64) ? val : (val & ((64'd1 << w) - 64'd1));
    endfunction

    // Erwartetes status_word: {dropped saturiert auf 16 Bit, overflow, 0..., count}
    function [31:0] exp_status(input integer idx);
        reg [15:0] d16;
        begin
            d16 = (m_drop[idx] > 64'hFFFF) ? 16'hFFFF : m_drop[idx][15:0];
            exp_status = {d16, m_ovf[idx], 15'd0} | (m_count[idx] & 32'h7FFF);
        end
    endfunction

    function count_matches(input integer idx, input [31:0] dut_c);
        count_matches = (dut_c == m_count[idx]);
    endfunction

    task model_reset_all;
        integer idx, k;
        for (idx = 0; idx < 4; idx = idx + 1) begin
            m_tick[idx] = 0; prev_m_tick[idx] = 0; m_head[idx] = 0; m_tail[idx] = 0;
            m_count[idx] = 0; m_ovf[idx] = 0; m_drop[idx] = 0; m_exp_ts[idx] = 0; m_exp_dat[idx] = 0;
            for (k = 0; k < MAX_DEPTH; k = k + 1) begin
                m_q_ts[idx][k] = 0; m_q_data[idx][k] = 0;
            end
        end
    endtask

    task model_step_inst(
        input integer idx, input integer ts_w, input integer data_w, input integer depth,
        input integer drop_w, input w_en, input [63:0] w_dat, input p_en, input c_log
    );
        reg do_p, do_w;
        reg [63:0] ts_now, dat_m, drop_max;
        begin
            ts_now   = mask_bits(ts_w, m_tick[idx]);
            dat_m    = mask_bits(data_w, w_dat);
            drop_max = (drop_w >= 64) ? 64'hFFFF_FFFF_FFFF_FFFF : ((64'd1 << drop_w) - 64'd1);
            if (c_log) begin
                m_head[idx] = 0; m_tail[idx] = 0; m_count[idx] = 0; m_ovf[idx] = 0; m_drop[idx] = 0;
            end else begin
                do_p = p_en && (m_count[idx] > 0);
                do_w = w_en;
                if (do_w && do_p) begin
                    if (m_count[idx] == depth) cov_wr_pop_f = cov_wr_pop_f + 1;
                    m_head[idx] = (m_head[idx] + 1) % depth;
                    m_q_ts[idx][m_tail[idx]] = ts_now; m_q_data[idx][m_tail[idx]] = dat_m;
                    m_tail[idx] = (m_tail[idx] + 1) % depth;
                end else if (do_w && !do_p) begin
                    if (m_count[idx] < depth) begin
                        m_q_ts[idx][m_tail[idx]] = ts_now; m_q_data[idx][m_tail[idx]] = dat_m;
                        m_tail[idx] = (m_tail[idx] + 1) % depth; m_count[idx] = m_count[idx] + 1;
                    end else begin
                        cov_drop = cov_drop + 1; m_ovf[idx] = 1'b1;
                        if (m_drop[idx] < drop_max) m_drop[idx] = m_drop[idx] + 64'd1;
                        else cov_sat = cov_sat + 1;
                    end
                end else if (!do_w && do_p) begin
                    m_head[idx] = (m_head[idx] + 1) % depth; m_count[idx] = m_count[idx] - 1;
                end
            end
            prev_m_tick[idx] = m_tick[idx];
            m_tick[idx] = mask_bits(ts_w, m_tick[idx] + 64'd1);
            if ((ts_w < 64) && (m_tick[idx] < prev_m_tick[idx])) cov_wrap = cov_wrap + 1;
            m_exp_ts[idx]  = (m_count[idx] > 0) ? m_q_ts[idx][m_head[idx]]   : 64'd0;
            m_exp_dat[idx] = (m_count[idx] > 0) ? m_q_data[idx][m_head[idx]] : 64'd0;
        end
    endtask

    task check_cond(input [48*8-1:0] label, input cond);
        begin
            check_id = check_id + 1;
            if (cond) pass_cnt = pass_cnt + 1;
            else begin
                fail_cnt = fail_cnt + 1;
                if (fail_logged < MAX_FAIL_LOG) begin
                    $display("FAIL [%0d @ cyc=%0d]: %0s", check_id, cyc_cnt, label);
                    fail_logged = fail_logged + 1;
                end
            end
        end
    endtask

    task verify_cycle(input [32*8-1:0] tag);
        reg ok0, ok1, ok2, ok3;
        begin
            ok0 = count_matches(0, {25'd0, cnt_ref}) && ({32'd0, tn_ref} === m_tick[0]) &&
                  ({32'd0, hts_ref} === m_exp_ts[0]) && ({40'd0, hdata_ref} === m_exp_dat[0]) &&
                  (ovf_ref === m_ovf[0]) && ({32'd0, drop_ref} === m_drop[0]) && (sw_ref === exp_status(0));
            ok1 = count_matches(1, {29'd0, cnt_small}) && ({56'd0, tn_small} === m_tick[1]) &&
                  ({56'd0, hts_small} === m_exp_ts[1]) && ({56'd0, hdata_small} === m_exp_dat[1]) &&
                  (ovf_small === m_ovf[1]) && ({60'd0, drop_small} === m_drop[1]) && (sw_small === exp_status(1));
            ok2 = count_matches(2, {28'd0, cnt_odd}) && ({48'd0, tn_odd} === m_tick[2]) &&
                  ({48'd0, hts_odd} === m_exp_ts[2]) && ({56'd0, hdata_odd} === m_exp_dat[2]) &&
                  (ovf_odd === m_ovf[2]) && ({32'd0, drop_odd} === m_drop[2]) && (sw_odd === exp_status(2));
            ok3 = count_matches(3, {29'd0, cnt_async}) && ({56'd0, tn_async} === m_tick[3]) &&
                  ({56'd0, hts_async} === m_exp_ts[3]) && ({56'd0, hdata_async} === m_exp_dat[3]) &&
                  (ovf_async === m_ovf[3]) && ({60'd0, drop_async} === m_drop[3]) && (sw_async === exp_status(3));
            if (fail_logged < MAX_FAIL_LOG) begin
                if (!ok0) $display("  u_ref (%0s): cnt=%0d/%0d tn=%0h/%0h hts=%0h/%0h hdat=%0h/%0h ovf=%b/%b drop=%0d/%0d", tag, cnt_ref, m_count[0], tn_ref, m_tick[0], hts_ref, m_exp_ts[0], hdata_ref, m_exp_dat[0], ovf_ref, m_ovf[0], drop_ref, m_drop[0]);
                if (!ok1) $display("  u_small (%0s): cnt=%0d/%0d tn=%0h/%0h hts=%0h/%0h hdat=%0h/%0h ovf=%b/%b drop=%0d/%0d", tag, cnt_small, m_count[1], tn_small, m_tick[1], hts_small, m_exp_ts[1], hdata_small, m_exp_dat[1], ovf_small, m_ovf[1], drop_small, m_drop[1]);
                if (!ok2) $display("  u_odd (%0s): cnt=%0d/%0d tn=%0h/%0h hts=%0h/%0h hdat=%0h/%0h ovf=%b/%b drop=%0d/%0d", tag, cnt_odd, m_count[2], tn_odd, m_tick[2], hts_odd, m_exp_ts[2], hdata_odd, m_exp_dat[2], ovf_odd, m_ovf[2], drop_odd, m_drop[2]);
                if (!ok3) $display("  u_async (%0s): cnt=%0d/%0d tn=%0h/%0h hts=%0h/%0h hdat=%0h/%0h ovf=%b/%b drop=%0d/%0d", tag, cnt_async, m_count[3], tn_async, m_tick[3], hts_async, m_exp_ts[3], hdata_async, m_exp_dat[3], ovf_async, m_ovf[3], drop_async, m_drop[3]);
            end
            check_cond({tag, " u_ref"}, ok0);
            check_cond({tag, " u_small"}, ok1);
            check_cond({tag, " u_odd"}, ok2);
            check_cond({tag, " u_async"}, ok3);
        end
    endtask

    task tick_cycle(input w_en, input [31:0] w_dat, input p_en, input c_log, input [32*8-1:0] tag);
        begin
            @(negedge clk);
            wr_en = w_en; pop_en = p_en; clr_log = c_log;
            stim_d24 = w_dat[23:0]; stim_d8 = w_dat[7:0];
            model_step_inst(0, 32, 24, 64, 32, w_en, {32'd0, w_dat[23:0]}, p_en, c_log);
            model_step_inst(1,  8,  8,  4,  4, w_en, {56'd0, w_dat[7:0]},  p_en, c_log);
            model_step_inst(2, 16,  8,  6, 32, w_en, {56'd0, w_dat[7:0]},  p_en, c_log);
            model_step_inst(3,  8,  8,  4,  4, w_en, {56'd0, w_dat[7:0]},  p_en, c_log);
            @(posedge clk);
            #1;
            cyc_cnt = cyc_cnt + 1;
            verify_cycle(tag);
        end
    endtask

    integer seed, i, k, w_prob, p_prob;
    reg [31:0] r_u, prev_ts_t5;
    reg r_w, r_p, r_c;
    reg [7:0] exp_ts_s0, exp_ts_s1;

    always #CLK_HALF clk = ~clk;

    initial begin
        clk = 0; rst_n = 0; wr_en = 0; pop_en = 0; clr_log = 0;
        stim_d24 = 0; stim_d8 = 0; seed = RAND_SEED;
        model_reset_all;

        repeat (2) @(posedge clk);
        #1;
        check_cond("T1 reset state",
                   (cnt_ref === 0) && (hts_ref === 0) && (hdata_ref === 0) && (!ovf_ref) && (drop_ref === 0) && (tn_ref === 0) &&
                   (cnt_small === 0) && (cnt_odd === 0) && (cnt_async === 0) && (tn_small === 0) && (tn_odd === 0) && (tn_async === 0));
        rst_n = 1'b1;

        for (i = 0; i < 260; i = i + 1) tick_cycle(0, 32'd0, 0, 0, "T2 tick");
        check_cond("T2 u_small 8-bit wrap", tn_small === 8'd4);

        tick_cycle(1, 32'h00A5_5A3C, 0, 0, "T3 single write");
        check_cond("T3 u_ref single entry", (cnt_ref === 7'd1) && (hdata_ref === 24'hA5_5A3C));

        for (i = 0; i < 10; i = i + 1) tick_cycle(0, 32'd0, 0, 0, "T4 hold head");
        check_cond("T4 head stable without pop", (cnt_ref === 7'd1) && (hdata_ref === 24'hA5_5A3C));
        tick_cycle(0, 32'd0, 1, 0, "T4 pop last");

        for (i = 1; i <= 4; i = i + 1) tick_cycle(1, 32'h000100 + i, 0, 0, "T5 push4");
        prev_ts_t5 = 0;
        for (i = 1; i <= 4; i = i + 1) begin
            check_cond("T5 pop4 head data", hdata_ref === (24'h000100 + i[23:0]));
            if (i > 1) check_cond("T5 strictly increasing ts", hts_ref > prev_ts_t5);
            prev_ts_t5 = hts_ref;
            tick_cycle(0, 32'd0, 1, 0, "T5 pop4");
        end

        tick_cycle(0, 32'd0, 1, 0, "T6 pop empty");
        check_cond("T6 empty pop no underflow", (cnt_ref === 0) && (hts_ref === 0) && (!ovf_ref) && (drop_ref === 0));

        for (i = 0; i < 64; i = i + 1) begin
            tick_cycle(1, 32'h000200 + i, 0, 0, "T7 fill");
            if (i == 3)  check_cond("T7 u_small depth=4 no ovf", (cnt_small === 3'd4) && (!ovf_small));
            if (i == 5)  check_cond("T7 u_odd depth=6 no ovf",   (cnt_odd   === 4'd6) && (!ovf_odd));
            if (i == 63) check_cond("T7 u_ref depth=64 no ovf",  (cnt_ref   === 7'd64) && (!ovf_ref));
        end

        tick_cycle(1, 32'h0003FF, 0, 0, "T8 write full");
        check_cond("T8 full write overflow & saturation",
                   ovf_ref && (drop_ref === 32'd1) && ovf_small && (drop_small === 4'd15) && ovf_odd && (drop_odd === 32'd59));

        tick_cycle(1, 32'h0004EE, 1, 0, "T9 wr+pop full");
        check_cond("T9 wr+pop full keeps depth",
                   (cnt_ref === 7'd64) && (drop_ref === 32'd1) && (cnt_small === 3'd4) && (cnt_odd === 4'd6) && (drop_odd === 32'd59));

        tick_cycle(0, 32'd0, 0, 1, "T10 clr before empty");
        tick_cycle(1, 32'h000555, 1, 0, "T10 wr+pop empty");
        check_cond("T10 wr+pop empty count=1",
                   (cnt_ref === 7'd1) && (hdata_ref === 24'h000555) && (cnt_small === 3'd1) && (cnt_odd === 4'd1));

        for (i = 0; i < 65; i = i + 1) tick_cycle(1, 32'h000600 + i, 0, 0, "T11 fill ovf");
        for (i = 0; i < 64; i = i + 1) tick_cycle(0, 32'd0, 1, 0, "T11 drain");
        check_cond("T11 overflow sticks after drain",
                   (cnt_ref === 0) && ovf_ref && (cnt_small === 0) && ovf_small && (cnt_odd === 0) && ovf_odd);

        tick_cycle(1, 32'h000777, 1, 1, "T12 clr priority");
        check_cond("T12 clr_log clears all",
                   (cnt_ref === 0) && (!ovf_ref) && (drop_ref === 0) && (cnt_small === 0) && (!ovf_small) && (cnt_odd === 0) && (!ovf_odd));

        for (i = 0; i < 18; i = i + 1) begin
            tick_cycle(1, 32'h000800 + i, 0, 0, "T13 alt wr");
            tick_cycle(0, 32'd0, 1, 0, "T13 alt rd");
        end

        tick_cycle(1, 32'h0012_3456, 0, 0, "T14 prep");
        #1; rst_n = 1'b0; #1;
        check_cond("T14 u_async immediate zero", (cnt_async === 0) && (hts_async === 0) && (hdata_async === 0) && (tn_async === 0));
        check_cond("T14 sync hold until posedge", (cnt_ref === 7'd1) && (cnt_small === 3'd1) && (cnt_odd === 4'd1));
        @(negedge clk); wr_en = 0; pop_en = 0; clr_log = 0;
        @(posedge clk); #1;
        model_reset_all;
        check_cond("T14 sync zero after posedge", (cnt_ref === 0) && (tn_ref === 0) && (cnt_small === 0) && (cnt_odd === 0));
        rst_n = 1'b1;

        while (tn_small !== 8'd254) tick_cycle(0, 32'd0, 0, 0, "T15 seek 254");
        exp_ts_s0 = tn_small;
        tick_cycle(1, 32'h0000FE, 0, 0, "T15 wr pre-wrap");
        while (tn_small !== 8'd2) tick_cycle(0, 32'd0, 0, 0, "T15 post-wrap wait");
        exp_ts_s1 = tn_small;
        tick_cycle(1, 32'h000002, 0, 0, "T15 wr post-wrap");
        check_cond("T15 pre-wrap head_ts == 254", hts_small === exp_ts_s0);
        tick_cycle(0, 32'd0, 1, 0, "T15 pop pre-wrap");
        check_cond("T15 post-wrap head_ts == 2", hts_small === exp_ts_s1);
        tick_cycle(0, 32'd0, 1, 0, "T15 pop post-wrap");

        cov_drop = 0; cov_sat = 0; cov_wr_pop_f = 0; cov_wrap = 0;
        tick_cycle(0, 32'd0, 0, 1, "RAND init clear");
        for (k = 0; k < 20000; k = k + 1) begin
            r_u = $random(seed);
            w_prob = ((k % 1200) < 350) ? 90 : 40;
            p_prob = ((k % 1200) < 350) ? 15 : 35;
            r_c = ((r_u % 1000) < 5);
            r_w = (((r_u / 1000) % 100) < w_prob);
            r_p = (((r_u / 100000) % 100) < p_prob);
            tick_cycle(r_w, r_u, r_p, r_c, "RAND");
        end

        check_cond("RAND coverage drop > 0",        cov_drop > 0);
        check_cond("RAND coverage saturation > 0",  cov_sat > 0);
        check_cond("RAND coverage wr+pop@full > 0", cov_wr_pop_f > 0);
        check_cond("RAND coverage wrap > 0",        cov_wrap > 0);

        // SAT16: dropped > 0xFFFF muss in status_word[31:16] als 0xFFFF erscheinen (DROP_W=32)
        tick_cycle(0, 32'd0, 0, 1, "SAT16 clear");
        for (k = 0; k < 65600; k = k + 1) tick_cycle(1, k, 0, 0, "SAT16");
        check_cond("SAT16 u_ref dropped > 0xFFFF", drop_ref > 32'h0000_FFFF);
        check_cond("SAT16 u_ref status_word saturiert", sw_ref === {16'hFFFF, 1'b1, 8'd0, 7'd64});
        check_cond("SAT16 u_small status_word 4-Bit-dropped", sw_small === {16'h000F, 1'b1, 12'd0, 3'd4});
        tick_cycle(0, 32'd0, 0, 1, "SAT16 clear end");
        check_cond("SAT16 clear -> status_word 0", (sw_ref === 32'd0) && (sw_small === 32'd0) && (sw_odd === 32'd0) && (sw_async === 32'd0));

        $display("Coverage: drop=%0d, sat=%0d, wr_pop_full=%0d, wrap=%0d", cov_drop, cov_sat, cov_wr_pop_f, cov_wrap);
        $display("Summary: %0d/%0d passed (failed=%0d)", pass_cnt, check_id, fail_cnt);
        if (fail_cnt != 0) $fatal(1, "tb_evt_log failed with %0d errors", fail_cnt);
        $finish;
    end
endmodule
