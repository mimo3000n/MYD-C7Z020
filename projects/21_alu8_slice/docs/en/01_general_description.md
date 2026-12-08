<!-- source: ../01_allgemeine_beschreibung.md sha256:4f1f18f09668f34b -->
# 21_alu8_slice — General description

Project 21 builds an 8-bit ALU from two 4-bit slices, the way it was done in the 1970s with the **74181** (ALU) and the **74182** (carry-lookahead). Stage 1 is the behavioral model with an exhaustive test; the slices are cut so that a gate model and a carry-lookahead unit can drive the same ports in the next stages.

## Core idea: one adder for almost everything

The 74181 uses its S lines to select what reaches the B input of its adder. The same principle carries 12 of the 16 opcodes here:

| OP | Name | B input of the slices | Cin | Note |
| :---: | :--- | :--- | :---: | :--- |
| 0 / 1 | ADD / ADC | B | 0 / cin | |
| 2 / 3 | SUB / SBC | ~B | 1 / cin | A − B = A + ~B + 1; C = **no borrow** |
| 8 / B | LSL / ROL | A | 0 / cin | A + A (74181: "A plus A"); V masked |
| D | INC | 00 | 1 | V exactly at A = 7F |
| E | DEC | FF | 0 | A + FF = A − 1 (74181: "A minus 1"); C = 0 only at A = 00 |
| F | PASS | 00 | 0 | |
| 4–7 | AND, OR, XOR, NOT | — | — | logic mode (74181: M = 1), no carry |
| 9 / A / C | LSR / ASR / ROR | — | — | right link, shift-in 0 / A7 / cin; C = A0 |

The 74181 has no right link (`sr_in`/`sr_out`): it cannot shift right. The link is modeled on the **Am2901**, a 4-bit slice with its own shifter at both ends.

## Flags

`N Z C V` in ARM order, plus `H` (= C4, the carry between the slices) and `P`, `G`, `Z` per slice.

- **C and V** are two readings of the same 8 bits: C reports an unsigned overflow (result > 255, or a borrow), V a signed overflow (outside −128..127). In the adder, V = c7 ⊕ c8.
- **UPD** (`FLAGS[7:4]`) is the write mask: which flags a CPU would take over after this op (the "affected flags" column of the 04 specification). The combinational ALU delivers all flags; whether a CPU keeps C on AND (6502) or clears it (Z80, x86) is decided only by its flag register.

## Comparison with 04 and 11

| | `04_alu_8bit` | `11_cpu_8bit` | 21 |
| :--- | :--- | :--- | :--- |
| C after SUB | no borrow (`~tmp[8]`) | **borrow** (`sub_res[8]`) | as 04 |
| C on AND/OR/XOR/NOT | 0 | unchanged | 0, UPD = N Z |
| V | present, 0 on LSL/ROL | not present | as 04 |

The ALU from 04 never had a testbench. It runs here unmodified as a reference (`tb/ref_alu_8bit_04.v`) and is thereby fully checked for the first time: 0 mismatches over all 2 M vectors. For stage 4 this means: swapping the ALU in 11 for this one inverts the meaning of `JC` after `SUB`.

## Built-in self-test (BIST)

The BIST drives **the same core** the dashboard displays, through a mux at its inputs, compares its outputs with its own flat reference and builds a MISR signature (CRC-32 polynomial `04C11DB7`, seed `FFFFFFFF`). One vector per clock: 16 ops × 2 Cin × 65,536 pairs = 2,097,152 vectors in ≈ 21 ms.

Two things keep the test from confirming itself:

- **Signature against a third model:** Python recomputes the signature independently. If core and reference share the same mistake, the signature still does not match.
- **Stuck-at injection with a predicted error count:** R0 stuck-at-0 on ADD must give exactly 65,536 errors, Z stuck-at-1 on AND exactly 2 × (65,536 − 3⁸) = 117,950. A BIST that always reports PASS is caught here.

The prediction relies on the linearity of the MISR over GF(2): the signature of an op sequence is M·sig ⊕ C_op per op (M = 32×32 matrix for 131,072 steps), and a stuck-at bit changes each word by one summand (w & m or ~w & m). `sw/gen_tables.py` builds the tables once; the board then computes 16 matrix steps instead of 2 M iterations.

## Event log

One event per change of `STATUS[15:0]` = {flags, OP, R} in the manual path. During the BIST the display holds the last manual state and the log is disabled; otherwise the 64-entry FIFO would overflow within microseconds.
