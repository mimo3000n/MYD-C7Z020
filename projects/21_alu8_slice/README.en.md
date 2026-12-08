<!-- source: README.md sha256:3b64997f874e4ab9 -->
# 21_alu8_slice — 8-bit ALU built from two 4-bit slices (MYD-C7Z020-V2)

An 8-bit ALU in the style of the **74181** (ALU slice) and the **Am2901** (shift link between slices) on the **MYIR MYD-C7Z020-V2** (`xc7z020clg400-1`, 100 MHz `FCLK_CLK0`, AXI4-Lite at `0x43C00000`). Opcodes and flags follow `04_alu_8bit`. A built-in self-test (BIST) runs on the same core instance and checks all 2,097,152 input vectors in ≈ 21 ms; a web dashboard runs at `http://192.168.50.2:8080`.

![Dashboard: FF+01, carry through both slices](docs/images/02_21_alu8_slice.png)

## Verified figures (`HW 0x21010000` / `SW v0.1.0`, Vivado 2026.2)

Build `2026-12-08 18:08:21` (`USR_ACCESSE2` = `0x46352215`), PS7 from `common/vivado/myir_ps7_preset.tcl`.

| Metric | Value | Details |
| :--- | :---: | :--- |
| **Clock (`clk_fpga_0`)** | `100.000 MHz` (`10.000 ns`) | |
| **Timing (setup)** | `WNS = +1.787 ns` | longest path `u_st/t_a_reg` → core → `disp_flags_reg` (functionally a false path, see [02](docs/en/02_verilog_deep_dive.md#timing)) |
| **Timing (hold)** | `WHS = +0.036 ns` | |
| **Slice LUTs** | `1005 / 53200` (`1.89 %`) | `u_core` 51, `u_st` (incl. `alu8_ref`) 186, `u_evt_log` 241, `u_evt_detect` 10, rest AXI interconnect |
| **Slice registers** | `1004 / 106400` (`0.94 %`) | **0 FDCE**, synchronous resets only; `CARRY4`: 68 |
| **Latches** | none | |
| **Simulation** | `9/9` slice, `38/38` reference vs. 04, `35/35` composite, `12/12` BIST, `86/86` AXI | every one exhaustive; `test_sw.sh`: 67 checks + JS model |
| **Board** | BIST, all 16 ops: `PASS`, 0 errors, signature `0x4E254190` | = simulation = Python = JS; cross-check mask `8421`, V stuck-at-1: 491,520 errors, exactly as predicted |

## Five models, one signature

The MISR signature `0x4E254190` over all 2 M words `{UPD, N Z C V, R}` comes out identical for the slice core (`alu8_slice_core`), the flat reference (`alu8_ref`), the unmodified ALU from `04_alu_8bit`, the Python model (`sw/alu_model.py`) and the JS model in the web UI. Because the MISR is linear over GF(2), the backend predicts signature and error count for **any** op mask and stuck-at injection from tables, without recomputing the vectors.

## Documentation

- [01 — General description](docs/en/01_general_description.md) (opcodes, flags, comparison with 04 and 11)
- [02 — Verilog deep dive & AXI4-Lite register map](docs/en/02_verilog_deep_dive.md)
- [03 — Web dashboard & REST API](docs/en/03_web_dashboard.md) (with screenshots)
- [04 — Build, deploy & test workflow](docs/en/04_workflow.md)
- [05 — Core and slice line by line](docs/en/05_alu8_slice_core_line_by_line.md) (what each line does and why it is written that way)
- [Image list](docs/images/README.md) · [RTL schematics](docs/schematics/)

## Known limitations

- Stage 1 is a **behavioral model**: the slices add with `+`, so carry propagation delays are not visible. The gate model (ripple step by step) follows in stage 2, carry-lookahead (74182) and carry-select in stage 3.
- Stuck-at injection acts at the BIST compare point, not inside the core. A fault on C4 (`inj_sel` 12) is reserved and will come with the gate model.
- After power-up there is one event in the log (display reset `Z=0` → first evaluation `00+00`, `Z=1`). Will be fixed with the next HW patch.
