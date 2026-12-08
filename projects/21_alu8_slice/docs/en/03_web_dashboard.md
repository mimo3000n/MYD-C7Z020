<!-- source: ../03_web_dashboard.md sha256:af99ff7c24510524 -->
# 21_alu8_slice — Web dashboard & REST API

## Architecture

`sw/alu8_slice_web.py` (Python 3, standard library + `common/py`) accesses the registers through `/dev/mem` and serves `sw/web_ui/index.html`. With `--mock`, `MockRegs` replaces the hardware with a register bank that behaves the same way (core from `alu_model.py`, BIST artificially runs for 1 s with progress). Hardware and mock paths share all decoding; only `_rd32`/`_wr32` differ.

## Page layout

| Area | Content |
| :--- | :--- |
| Operands & operation | bit switches A/B, Cin, 16 opcodes, corner cases; an "unsigned / signed" box showing why C and V differ |
| Result & slices | R, flags (dashed = not in UPD), both slices with A, B', F, P/G/Z, ci/co; C4, C8 and the right link light up when active |
| Self-test | op mask, injection, start/abort, progress; measured vs. predicted for vectors, errors, signature; first error |
| Event log | one entry per change of {flags, OP, R} |

Two check marks run with every poll: **Modell ✓** compares R, flags, UPD, H and P/G/Z of both slices from the hardware with `alu_model.py` (`model_check` in the status), **JS ✓** compares R and flags with the JS model in the browser (between `// ALU-EVAL-BEGIN` and `// ALU-EVAL-END`, checked by `test_sw.sh` over all vectors against the Verilog signature).

## Screenshots (mock, HW `0x21010000`, SW `v0.1.0`)

### 01 — ADD 3C+0F

![01](../images/01_21_alu8_slice.png)

C + F overflows in the lower slice; C4 = 1 carries into the upper one.

### 02 — ADD FF+01

![02](../images/02_21_alu8_slice.png)

The carry runs through both slices: Z = 1, C = 1. Unsigned 256 (too large), signed −1 + 1 = 0 (no overflow).

### 03 — ADD 7F+01

![03](../images/03_21_alu8_slice.png)

127 + 1 = −128 signed: V = 1, N = 1, but C = 0.

### 04 — SUB 00−01

![04](../images/04_21_alu8_slice.png)

Borrow → C = 0 (6502/ARM convention, as 04). B' in the slices is ~B.

### 05 — LSR 31

![05](../images/05_21_alu8_slice.png)

Right link: A4 moves from the upper into the lower slice, A0 becomes C.

### 06 — BIST over all 16 ops

![06](../images/06_21_alu8_slice.png)

2,097,152 vectors, 0 errors, signature `0x4E254190` = prediction.

### 07 — BIST ADD with R0 stuck-at-0

![07](../images/07_21_alu8_slice.png)

65,536 errors, as predicted; first error at A = 01, B = 00.

## REST endpoints (`http://192.168.50.2:8080`)

| Method | Path | Body | Effect |
| :--- | :--- | :--- | :--- |
| GET | `/api/status` | | version, operands, result, slices, `model_check`, `selftest` (with `expected`, `sig_ok`, `err_ok`) |
| GET | `/api/events?since_id=N&limit=M` | | events with R, OP, flags; `overflow`, `dropped` |
| POST | `/api/operands` | `{a, b, op, cin}` | one write to OPERANDS; `op` also by name (`"SUB"`); missing fields are kept |
| POST | `/api/selftest` | `{action: "start", opmask, inject: {mode, sel}}` or `{action: "abort"}` | 400 while a BIST is running; `sel` 12 (C4) only from stage 2 |
| POST | `/api/ctrl` | `{soft_reset}`, `{clear_events}` | `model` > 0 is rejected |

Example, BIST without a browser:

~~~bash
B=http://192.168.50.2:8080; J='Content-Type: application/json'
curl -s -X POST -H "$J" -d '{"action":"start","opmask":65535,"inject":{"mode":0}}' $B/api/selftest >/dev/null
curl -s $B/api/status | python3 -c "import json,sys; t=json.load(sys.stdin)['selftest']; print(t['pass'], hex(t['sig']), t['sig_ok'])"
~~~
