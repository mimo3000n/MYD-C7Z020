<!-- source: ../02_verilog_deep_dive.md sha256:89e85133d51cffc9 -->
# 21_alu8_slice — Verilog deep dive & AXI4-Lite register map

## Module hierarchy

~~~
axi_alu8_slice                 AXI4-Lite, core/BIST mux, display hold register
+-- alu8_slice_core  u_core    (keep_hierarchy) B/Cin/shift-in select, flags, UPD
|   +-- alu4_slice   u_lo      bits 3..0
|   `-- alu4_slice   u_hi      bits 7..4, Cin = C4 from u_lo
+-- alu_selftest     u_st      (keep_hierarchy) stimulus, compare, MISR, injection
|   `-- alu8_ref     u_ref     flat reference, formulated differently
+-- evt_detect       u_evt_detect
`-- evt_log          u_evt_log (common/rtl)
~~~

`tb/ref_alu_8bit_04.v` is the ALU from `04_alu_8bit`, copied byte for byte; it is used in simulation only.

## `alu4_slice`

Three modes: adder (`f = a + b + cin`, `cout`, `c3` = carry into bit 3), logic (`lop` AND/OR/XOR/NOT), shift right (`f = {sr_in, a[3:1]}`). `sr_out = a[0]` in every mode. `p`/`g` are group propagate and generate from a and b; in the adder `cout = g | (p & cin)` holds — exactly the equation the 74182 uses in stage 3 to compute the carry ahead.

## `alu8_slice_core`

The selection in the composite (table in [01](01_general_description.md)) sets `bx`, `ci`, the shift-in `ins` and `vmask`. Flags:

~~~
C = (mode == SHR) ? sr_out(lo) : c8          V = (c7 ^ c8) & ~vmask
Z = z_hi & z_lo                              N = f_hi[3]
~~~

The core is purely combinational. Vivado uses 60 LUT cells and no CARRY4 for it, Yosys uses 5 CARRY4 (comparison with the reference in the next section).

## Design decisions and alternatives

**Why slices:** resources are not the reason. In an FPGA, an adder with a ~B mux in front costs as much as a subtractor. The slice boundary is the interface for the next stages: the gate model (stage 2) and the 74182 or carry-select (stage 3) replace `alu4_slice` or the C4 link without touching the core's selection, flags or tests. That is why each slice already exports P, G and Z.

**The flat alternative already exists:** `alu8_ref`, the BIST reference. It is deliberately formulated differently: C as a comparison (result > 255, or A >= y + borrow), V as a range check, INC/DEC with y = 1. Measured on HW `0x21010000` (Vivado: cells per instance after implementation; Yosys: `synth_xilinx` of the module alone):

| Module | Vivado LUT | Vivado CARRY4 | Vivado MUXF7 | Yosys LUT | Yosys CARRY4 |
| :--- | :---: | :---: | :---: | :---: | :---: |
| `alu8_slice_core` (`u_core`) | 60 | 0 | 5 | 61 | 5 |
| `alu8_ref` (`u_st/u_ref`) | 87 | 13 | 3 | 90 | 17 |

The slice version is smaller because all flags fall out of one carry path (C = c8, V = c7 ^ c8). The reference needs its own adders for the comparison and the range check. Vivado places no CARRY4 in the core (4 bits wide, selection in front), Yosys does. `utilization_hier.rpt` reports 51 LUTs for `u_core`: it counts occupied LUT sites, here cells are counted, and two cells can share one LUT6 site.

**Pitfalls of the flat form:** `sum = a - b; C = sum[8]` yields the borrow (convention of 11), not "no borrow" as in 04 and 21. LSL and LSR need C from A7 or A0, not from the sum; without the V mask, ROL reports overflows that 04 does not know. A quickly written behavioral design fails `tb_alu8_ref` at once, which is what the testbench is for.

**What stage 1 does not show:** the slices add with `+`, and synthesis dissolves the boundary between `u_lo` and `u_hi` (`keep_hierarchy` only on `u_core` and `u_st`). Delay differences between ripple and lookahead only become visible with the gate model or a dedicated measurement instance.

## `alu_selftest`

Three-stage pipeline: stage 0 applies `{cin, b, a}` = 0..131071 for each enabled op (ops in ascending order), stage 1 registers the core and reference outputs (with injection on the core side), stage 2 compares, counts (saturating), records the first error and clocks the MISR:

~~~
sig = (sig << 1) ^ (sig[31] ? 32'h04C11DB7 : 0) ^ {16'd0, upd, n, z, c, v, r}
~~~

`opmask` and the injection setting are latched at start. Injection: `inj_mode` 1 = stuck-at-0, 2 = stuck-at-1; `inj_sel` 0..7 = R0..R7, 8 N, 9 Z, 10 C, 11 V.

## Register map (`0x43C00000`, `C_S_AXI_ADDR_WIDTH = 7`)

| Offset | Name | R/W | Bits |
| :--- | :--- | :---: | :--- |
| `0x00` | CTRL | RW | [0] soft_reset W1P, [2] st_start W1P, [3] st_abort W1P, [6:4] MODEL (0 = behavioral) |
| `0x04` | OPERANDS | RW | [7:0] A, [15:8] B, [19:16] OP, [20] CIN — byte-wise via WSTRB |
| `0x08` | RESULT | R | [7:0] R |
| `0x0C` | FLAGS | R | [3:0] N Z C V, [7:4] UPD N Z C V, [8] H (C4), [9] P_lo, [10] G_lo, [11] P_hi, [12] G_hi, [13] Z_lo, [14] Z_hi |
| `0x10` | STATUS | R | [31:16] event_seq, [15:0] {N Z C V, OP, R} |
| `0x14` | ST_STATUS | R | [0] busy, [1] done, [2] pass, [3] aborted, [31:16] errors per op (err_map) |
| `0x18` | VERSION | R | `0x21010000` |
| `0x1C` | BUILD_TS | R | `USR_ACCESSE2` |
| `0x20`–`0x30` | EVT_* | | event log as in `common/rtl/evt_log.v` (STATUS, HEAD_TS, HEAD_DATA, CTRL, TIME_NOW) |
| `0x34` | ST_ERR_CNT | R | mismatches, saturating |
| `0x38` | ST_FIRST_IN | R | {cin, op, b, a} of the first error |
| `0x3C` | ST_FIRST_OUT | R | [31:16] expected, [15:0] core, each {UPD, N Z C V, R} |
| `0x40` | ST_SIG | R | MISR signature |
| `0x44` | ST_PROGRESS | R | current vector {cin, op, b, a} |
| `0x48` | ST_INJECT | RW | [1:0] mode, [7:4] target |
| `0x4C` | ST_OPMASK | RW | [15:0], reset `FFFF` |
| `0x50` | ST_VEC_CNT | R | vectors checked |

RESULT, FLAGS and STATUS show the **last manual state**: while `busy`, the BIST drives the core inputs and the display holds.

## Timing

`WNS = +1.787 ns` at 100 MHz. The longest reported path runs from `u_st/t_a_reg` through the input mux and the core to `disp_flags_reg`. It is functionally a **false path**: `disp_*` only loads when `!st_busy`, and then the mux selects `a_r`, not `t_a`. Static timing analysis does not know this dependency. The core's flag path (two slices in ripple, then zero detect) is still the real bottleneck; the delay comparison in stage 3 needs its own measurement instance with registers directly around the core.

## Tests

| Testbench | Checks | Content |
| :--- | :---: | :--- |
| `tb_alu4_slice` | 9 | all 6144 vectors of one slice against an integer model, `cout = g ∨ (p ∧ cin)` |
| `tb_alu8_ref` | 38 | `alu8_ref` against 04 over 2 M vectors, UPD against the specification, corner cases |
| `tb_alu8_slice` | 35 | slice core against `alu8_ref` and 04 over 2 M vectors, H, P/G, Z per slice |
| `tb_alu_selftest` | 12 | full BIST run against the Python signature, stuck-at with an analytically known error count, abort |
| `tb_axi_alu8_slice` | 86 | registers, WSTRB, one event per write, BIST via AXI, hold register, soft reset |

Every check group has a counter-test with a deliberately inserted fault (e.g. ROL without V mask → exactly 65,536 errors). A trap from development: in `a[3:0] + ~b[3:0]`, `b` is first extended to the 5-bit width of the expression and then inverted; `{1'b0, ~b[3:0]}` forces the 4-bit inversion.
