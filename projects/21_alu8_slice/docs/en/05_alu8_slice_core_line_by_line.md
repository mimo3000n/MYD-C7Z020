<!-- source: ../05_alu8_slice_core_zeile_fuer_zeile.md sha256:ab9a8a18f75c08d8 -->
# 21_alu8_slice — `alu8_slice_core.v` and `alu4_slice.v` line by line

Purpose of this file: understand **what** each line does, **why** it is written this way and **why not differently**. It is based on HW `0x21010000`. Line numbers refer to `rtl/alu4_slice.v` (S for short) and `rtl/alu8_slice_core.v` (K for short). [02](02_verilog_deep_dive.md) gives the overview of hierarchy, flags and registers; this file is about the code itself.

## The idea in one sentence

The slice `alu4_slice` knows no opcodes, only three operating modes (add, logic, shift right). The core `alu8_slice_core` translates each of the 16 opcodes into a few control signals (B input, Cin, shift-in, mode) and builds the flags from the outputs of both slices. The 74181 (S lines, M) and the Am2901 divided the work exactly like this.

## Part 1: `alu4_slice.v`

### S1 — `` `timescale 1ns / 1ps ``

Defines what `#1` means, for simulation only. Synthesis ignores the line. It is still in every file because a `timescale` stays in force across file boundaries: a file without its own directive inherits the one of the file read before it, so the result would depend on the order of the files.

### S2–S11 — Header comment

The header comment is the slice's manual. It says what the module can do, what it does **not** decide by itself, and which properties the core may rely on. In the source, German umlauts are written as `ue`, `ae`, `oe` so that the file stays pure ASCII; some tools swallow special characters otherwise.

~~~verilog
// alu4_slice.v - 4-Bit-ALU-Scheibe, Verhaltensmodell (Stufe 1)
// Vorbild 74181 (Addierer + Logikmodus, P/G fuer 74182) und Am2901
// (Schiebeverbindung zum Nachbarn). Die Auswahl von B-Eingang, Cin und
// Einschub trifft der 8-Bit-Verbund; die Scheibe kennt nur drei Modi.
//   mode 0: Addierer  f = a + b + cin, cout, c3 (Uebertrag in Bit 3)
//   mode 1: Logik     lop 0 AND, 1 OR, 2 XOR, 3 NOT a
//   mode 2: rechts    f = {sr_in, a[3:1]}
// sr_out = a[0] in jedem Modus (Bit fuer die rechte Nachbarscheibe).
// p/g: Gruppen-Propagate/-Generate aus a, b; gelten unabhaengig vom Modus,
// im Addierer gilt cout == g | (p & cin).
~~~

Line by line:

- **S2 "4-bit ALU slice, behavioral model (stage 1)":** the slice processes 4 bits. Two of them side by side make the 8-bit ALU. "Behavioral model" means: the code describes *what* should come out (`a + b`), not which gates build it. Synthesis picks the gates itself. Stage 2 replaces this with a gate model.
- **S3 "modeled on the 74181 … P/G for the 74182":** from 1970 on, the 74181 was the standard chip for a 4-bit ALU; the 74182 is the matching carry-lookahead unit for several 74181. So that the 74182 can work, each slice provides two helper signals, P and G (explained in S27–S33).
- **S3–S4 "Am2901 (shift link to the neighbour)":** the Am2901 (AMD, 1975) was a 4-bit slice for building your own processors. It has wires at both ends through which a bit moves to the neighbouring slice during a shift. The idea comes from there; the 74181 does not have it.
- **S4–S5 "the selection … is made by the 8-bit composite":** the slice does **not** decide whether to subtract or increment. The core does that by giving the slice suitable inputs (for example ~B instead of B). The slice knows only three operating modes.
- **S6 `mode 0`:** add: `f = a + b + cin`. Plus two carries: `cout` out of the top bit, `c3` into the top bit.
- **S7 `mode 1`:** bitwise logic, selected by `lop`: 0 = AND, 1 = OR, 2 = XOR, 3 = NOT a (B is not needed for it).
- **S8 `mode 2`:** shift right by one position. `sr_in` comes in at the top, `a[0]` drops out at the bottom.
- **S9 `sr_out = a[0] in every mode`:** the lowest bit always goes to the right-hand neighbour slice, whatever mode is active. Why this matters is explained in S35.
- **S10–S11 `p/g … cout == g | (p & cin)`:** the two helper signals are always computed. In the adder they satisfy a fixed equation, which the test checks.

Abbreviations in this file:

| Short form | Meaning |
| :--- | :--- |
| ALU | Arithmetic Logic Unit, the unit for arithmetic and logic |
| Slice | a 4-bit part of the ALU; several side by side make the full width |
| `a`, `b` | the two operands, 4 bits each |
| `f` | result of the slice (function output, as on the 74181) |
| `cin`, `cout` | carry in / carry out: carry into and out of the slice |
| `c3` | carry into bit 3, i.e. into the top bit of the slice |
| `mode` | operating mode: 0 add, 1 logic, 2 shift right |
| `lop` | logic operation: which logic function in mode 1 |
| `sr_in`, `sr_out` | shift right in / out: bit that enters at the top or leaves at the bottom when shifting right |
| `p`, `g` | propagate / generate of the whole slice (S27–S33) |
| `z` | zero: the slice's result is 0000 |
| AND, OR, XOR, NOT | and, or, exclusive or, negation |

### S12–S26 — Ports

~~~verilog
input  wire [1:0] mode,   // 0 adder, 1 logic, 2 shift right
input  wire [1:0] lop,    // which logic function
output reg  [3:0] f,      // result
output reg        cout, c3,
output wire       p, g, z, sr_out
~~~

**What `wire` and `reg` really mean.** Verilog has two kinds of signals. Which one you use depends only on **how** a signal gets its value, not on what is built in hardware later:

| Type | Gets its value from | Behaviour in simulation |
| :--- | :--- | :--- |
| `wire` | `assign`, a module output or a port | a wire: always carries exactly what is driven onto it right now |
| `reg` | an assignment in an `always` or `initial` block | a variable: keeps the last assigned value until the block assigns a new one |

The name `reg` is historical. In the 1980s it meant "holds a value" in the simulator, not a component. Whether it becomes a flip-flop, a latch or just gates is decided by synthesis from the **block** in which the signal is assigned:

| Written like this | Result in hardware |
| :--- | :--- |
| `always @(posedge clk) q <= d;` | flip-flop: takes d only at the clock edge |
| `always @(*)`, signal gets a value in **every** case | plain gates (combinational logic), no storage |
| `always @(*)`, signal gets no value in **one** case | latch: must hold the old value, so storage is created, usually by accident |

`alu4_slice` is the second case: `f`, `cout` and `c3` are assigned in an `always @(*)` block, in every branch (defaults in S38–S40). That is why they must be declared `reg`, and still not a single flip-flop is created. `p`, `g`, `z` and `sr_out` come from `assign` and are therefore `wire`. Because of this constant confusion, SystemVerilog introduced the type `logic`, which can be used for both.

- **Two control inputs instead of an opcode.** `mode` selects the operating mode, `lop` the logic function. The 74181 separates them the same way: M selects arithmetic or logic, S3–S0 the function. This keeps the slice small and usable for any instruction set.
- **`c3` as an extra output.** For V the core needs the carry *into* the top bit (c7 = c3 of the upper slice). A real 74181 does not have this output; that is why designs with the 74181 often derive V externally from the sign bits.

### S27–S28 — Bit propagate and bit generate

~~~verilog
wire [3:0] pi = a ^ b;   // bit i passes a carry on
wire [3:0] gi = a & b;   // bit i generates a carry itself
~~~

**Starting point: long addition.** When adding by hand you work column by column from right to left and carry into the next column. Binary works the same way. In column i three bits meet: `a[i]`, `b[i]` and the carry `c[i]` from the column to the right. Out come the sum bit and the carry `c[i+1]` for the column to the left.

**The question behind P and G:** can you tell from `a[i]` and `b[i]` alone what happens to the carry, without knowing `c[i]`? Yes, there are exactly three cases:

| `a[i]` | `b[i]` | Case | Carry to the left `c[i+1]` | `gi` | `pi` |
| :---: | :---: | :--- | :--- | :---: | :---: |
| 0 | 0 | **kills** | always 0, whatever comes from the right | 0 | 0 |
| 0 | 1 | **propagates** | exactly what comes from the right | 0 | 1 |
| 1 | 0 | **propagates** | exactly what comes from the right | 0 | 1 |
| 1 | 1 | **generates** | always 1, whatever comes from the right | 1 | 0 |

- **Generate `gi = a & b`:** both bits are 1, 1 + 1 = 10. The column produces a carry by itself, without help from the right.
- **Propagate `pi = a ^ b`:** exactly one bit is 1. The column gives 1 + carry: if a carry comes from the right, the result is 10 and the carry moves on to the left; if none comes, it stays 1. The column is like an open gate.
- This gives the basic equation of all carry logic:

~~~
c[i+1] = gi | (pi & c[i])     "carry if the column generates one
                               or passes one on from the right"
~~~

**Example 0111 + 0001** (7 + 1):

| Column i | 3 | 2 | 1 | 0 |
| :--- | :---: | :---: | :---: | :---: |
| `a[i]` | 0 | 1 | 1 | 1 |
| `b[i]` | 0 | 0 | 0 | 1 |
| Case | kills | propagates | propagates | **generates** |
| Carry into the column `c[i]` | 1 | 1 | 1 | 0 (cin) |
| Sum bit `pi ^ c[i]` | 1 | 0 | 0 | 0 |

Column 0 generates the carry, columns 1 and 2 pass it on, column 3 kills it: result 1000 = 8, no `cout`. You can see that how far a carry runs is already written in the row "Case", before anything is added.

**Why this is useful.** An ordinary adder waits column by column for the carry (ripple): with 8 bits, a carry may in the worst case have to run through all 8 columns. Because `pi` and `gi` are known **immediately**, a separate circuit (carry-lookahead, the 74182) can compute the carries for all columns at the same time. That is the basis of stage 3. S32–S33 sum up the same for the whole slice: `p` = all four columns propagate, `g` = the slice as a whole generates a carry.

**Why XOR for `pi` and not OR?** Some books write `pi = a | b`. For the carry that is correct too: the only difference is the case 1/1, and there `gi = 1`, so the carry is 1 anyway. XOR has an advantage: the three cases then exclude each other (never `pi` and `gi` both 1), and the sum bit is simply `pi ^ c[i]`. With OR you would need an extra XOR for it.

### S29 — The sum, with explicit widths

~~~verilog
wire [4:0] sum = {1'b0, a} + {1'b0, b} + {4'd0, cin};
~~~

- **Five bits** for four-bit operands: bit 4 is the carry `cout`.
- **Why `{1'b0, a}` instead of just `a`?** Here `a + b + cin` would also be correct, because the left-hand side is 5 bits wide and Verilog extends all operands to the width of the expression. The notation makes the width visible and independent of context, though. That is the lesson from development: in `a + ~b`, `b` is **first** extended to 5 bits and **then** inverted, so bit 4 of `~b` is 1 and the carry is wrong in all 512 cases (checked with Icarus). Writing widths explicitly every time avoids the trap.
- **`{4'd0, cin}`** turns the 1-bit Cin into a 5-bit value. It is not required, but it keeps the rule: every operand visibly has the result width.

### S30 — Helper sum for c3

~~~verilog
wire [3:0] low = {1'b0, a[2:0]} + {1'b0, b[2:0]} + {3'd0, cin};
~~~

Adds only the lower three bits; `low[3]` is the carry into bit 3. **Why not differently?** There is a cheaper form: `c3 = sum[3] ^ a[3] ^ b[3]`, because the sum bit is `a3 ^ b3 ^ c3`. Both forms are equal (checked for all 512 inputs). The helper sum states more directly what is meant, and synthesis shares the common parts anyway. In the gate model of stage 2, c3 then simply falls out as an intermediate carry.

### S32–S33 — Group propagate and generate

~~~verilog
assign p = &pi;
assign g = gi[3] | (pi[3] & gi[2]) | (&pi[3:2] & gi[1]) | (&pi[3:1] & gi[0]);
~~~

- `p`: the whole slice passes a carry through if **every** bit passes it (`&pi` is the reduction AND).
- `g`: the slice generates a carry itself if one bit generates it and all bits above pass it on. The formula is the written-out lookahead equation.
- So `cout = g | (p & cin)` holds. `tb_alu4_slice` checks this for all inputs. The 74182 computes exactly this equation for several slices at once in stage 3, without waiting for the ripple.
- **Why independent of the mode?** The 74182 sits outside on the wires and does not know what the slice is doing. In logic mode `p`/`g` are meaningless but harmless: the core reads no carry in logic mode.

### S34 — Zero detect per slice

`z = (f == 4'd0)` compares the **result**, not the inputs, and holds in every mode. The core ANDs both `z` into the Z flag. This mirrors the 74181, where the open-collector A=B outputs of several chips are wired together, giving an AND without a gate.

### S35 — `sr_out = a[0]`

The bit that drops out at the bottom when shifting right goes to the right-hand neighbour slice. **Important:** it depends only on `a`, not on `f`. That is why there is no combinational loop, even though signals run in both directions between the slices: c4 from bottom to top, `sr_out` from top to bottom. If `sr_out` were derived from `f`, a path `u_lo → c4 → u_hi → f → sr_out → u_lo` could form, and synthesis and simulation would trip over the loop.

### S37–S58 — The behavioral block

~~~verilog
always @(*) begin
    f = 4'd0; cout = 1'b0; c3 = 1'b0;     // defaults
    case (mode)
        2'd0: begin f = sum[3:0]; cout = sum[4]; c3 = low[3]; end
        2'd1: case (lop) 0: f = a & b; 1: f = a | b; 2: f = a ^ b; default: f = ~a; endcase
        2'd2: f = {sr_in, a[3:1]};
        default: f = 4'd0;
    endcase
end
~~~

- **`always @(*)`** automatically puts every signal read into the sensitivity list. A hand-written list such as `@(a or b or mode)` easily misses one; simulation then differs from hardware.
- **Blocking assignment `=`.** In combinational blocks `=` is correct: lines are evaluated in order, later ones overwrite earlier ones. `<=` belongs in clocked blocks.
- **Defaults first.** Every output gets a value first. It therefore has a value in **every** branch, and synthesis creates no latch. Without the line `cout = 1'b0;`, `cout` would have no value in logic mode, Vivado would build a latch, and the build check (`Latches = 0`) aborts.
- **Consequence for the core:** in logic and shift mode, `cout` and `c3` are guaranteed 0. K56–K57 (C and V) rely on this.
- **`default: f = ~a`** for `lop` 3: NOT needs only A; `b` is ignored. Using `default` instead of `2'd3` also covers X values in simulation.
- **`2'd2: f = {sr_in, a[3:1]}`** is the right shift as a concatenation: `sr_in` comes in at the top, `a[0]` drops out (and continues via `sr_out`). A shift operator `>>` would always shift in 0 at the top; the concatenation lets the core decide what comes in.
- **`default: f = 4'd0`** for `mode` 3: never used, but it must be there so that no latch forms and simulation and hardware do the same.

## Part 2: `alu8_slice_core.v`

### K1–K9 — Header comment

The short forms `ADD B,0`, `SUB ~B,1` and so on are the whole idea in one table: for each arithmetic operation it lists what goes to the B input and what goes to Cin. This corresponds to the S lines of the 74181, which turn one adder into 16 arithmetic functions.

### K10–K21 — Ports

- **`flags` as `{N, Z, C, V}`** in one vector: same order as in the FLAGS register and in 04, so the AXI part can pass them on unchanged.
- **`upd` as `output reg`**, because it is produced in the same `always` block as the decoding (see K31). Again not a register.
- **`h` = C4**, the carry between the slices. This is exactly the half-carry flag of the 8080/Z80 (H or AC): carry from bit 3 into bit 4. Those CPUs need it for `DAA`, the correction of BCD numbers. Here it comes for free, because the slice boundary lies exactly there.
- **`p_lo`, `g_lo`, `p_hi`, `g_hi`, `z_lo`, `z_hi`** only go outside, to the dashboard and later to the 74182. The core does not need them for the 8-bit result (except `z_*` for Z).

### K22 — `localparam`

~~~verilog
localparam [1:0] M_ADD = 2'd0, M_LOG = 2'd1, M_SHR = 2'd2;
~~~

Names instead of numbers for the modes. `localparam` instead of `parameter`: nobody outside should be able to change the encoding, it has to match `alu4_slice`. `localparam` instead of `` `define ``: a `` `define `` applies globally to every file read afterwards and can collide elsewhere. The width `[1:0]` is given so that the comparison `mode == M_SHR` (K56) compares two values of equal width. `M_ADD = 0` is deliberate: the default in K31 is then "adder", and PASS falls into this mode without a case of its own.

### K24–K28 — Internal signals

- `bx`, `ci`, `ins`, `vmask`, `mode` are `reg` because they are produced in the `always` block; in hardware they are a multiplexer.
- `c4`, `c8`, `c7` are named from the 8-bit point of view: c4 = carry into bit 4, c8 = out of bit 7, c7 = into bit 7. For the upper slice, c7 is its `c3`. The names make the flag formulas in K56–K57 readable.
- `c3_lo` is connected but never read; synthesis removes it. It is there so that both instances connect all ports the same way and an open port does not look like an oversight.

### K30–K47 — The decoding

~~~verilog
always @(*) begin
    bx = b; ci = 1'b0; ins = 1'b0; vmask = 1'b0; mode = M_ADD; upd = 4'b1100;
    case (op)
        ...
    endcase
end
~~~

**K31, defaults:** as in the slice, every signal gets a value first, so no latch forms. There is a second benefit: each `case` branch names only what is **different** from the default. The default is chosen to fit ADD (except for `upd`) and the logic opcodes. `upd = 4'b1100` means "N and Z", the default for logic and PASS.

What each opcode sets (from K33–K45):

| OP | Instruction | mode | bx | ci | ins | vmask | upd | Computation |
| :---: | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| 0 | ADD | ADD | B | 0 | – | 0 | NZCV | A + B |
| 1 | ADC | ADD | B | cin | – | 0 | NZCV | A + B + cin |
| 2 | SUB | ADD | ~B | 1 | – | 0 | NZCV | A + ~B + 1 = A − B |
| 3 | SBC | ADD | ~B | cin | – | 0 | NZCV | A − B − (1 − cin) |
| 4–7 | AND OR XOR NOT | LOG | B | – | – | 0 | NZ | `lop = op[1:0]` |
| 8 | LSL | ADD | A | 0 | – | 1 | NZC | A + A = A << 1 |
| 9 | LSR | SHR | – | – | 0 | – | NZC | 0 → A7 … A0 → C |
| A | ASR | SHR | – | – | A7 | – | NZC | sign is kept |
| B | ROL | ADD | A | cin | – | 1 | NZC | A + A + cin |
| C | ROR | SHR | – | – | cin | – | NZC | cin → A7 … A0 → C |
| D | INC | ADD | 00 | 1 | – | 0 | NZCV | A + 1 |
| E | DEC | ADD | FF | 0 | – | 0 | NZCV | A + FF = A − 1 |
| F | PASS | ADD | 00 | 0 | – | 0 | NZ | A + 0 |

Why exactly this way:

- **SUB via ~B and Cin = 1 (K35).** A − B = A + (two's complement of B) = A + ~B + 1. `~B` is the ones' complement; the missing 1 comes in via Cin. There is no subtractor; the same adder computes both. Consequence: C = 1 means "no borrow" (6502, ARM). In 11 it is the other way round, see [02](02_verilog_deep_dive.md).
- **SBC with `ci = cin` (K36).** With the convention "C = no borrow", a set C is exactly the +1 that SUB needs. That is why chaining byte by byte works without inverting: first SUB, then SBC with the C of the previous byte.
- **LSL as A + A (K38).** Shifting left is doubling. Bit 7 drops out as carry c8 and automatically becomes C. No separate shifter is needed, and ROL (K41) is the same with `ci = cin`: Cin is shifted in at the bottom. The 74181 knows this function as "A plus A".
- **`vmask` for LSL and ROL.** Arithmetically, A + A yields a V (the sign changed). But the 04 specification says LSL/ROL do not set V. So the core masks it. The 68000 does it differently: its ASL reports in V whether the sign changed. Both are a choice, not a necessity.
- **Shifting right via the right link (K39, K40, K42).** An adder can only shift left (the carry runs upward). Shifting right needs separate wires. The core only decides what enters the top of the upper slice: 0 (LSR), A7 (ASR, sign is kept), cin (ROR). ROR is thus a rotate **through** carry, as on the 6502.
- **INC via B = 00, Cin = 1 (K43)** and **DEC via B = FF, Cin = 0 (K44).** FF is −1 in two's complement, so A + FF = A − 1. ~B is **not** involved here. For DEC, C is 0 only at A = 00 (a borrow happens there), V only at A = 80. For INC, V is set exactly at A = 7F, C at A = FF.
- **Logic with `lop = op[1:0]` (K37, K49).** Opcodes 4–7 are laid out in 04 so that the lower two bits select AND, OR, XOR, NOT directly. That is why the core needs only one case for all four. An opcode table designed for cheap decoding saves logic; real CPUs are full of such assignments.
- **PASS as `default` (K45).** A + 0 + 0 yields A, Z and N are right by themselves, C and V are 0. It is the only case without a line of its own. `default` instead of `4'hF` also covers X values in simulation.
- **`case` instead of `if … else if`.** All cases are mutually exclusive; `case` expresses a multiplexer without priority. An `if` chain would describe a priority that does not exist and reads worse with 16 cases.
- **`4'h4, 4'h5, 4'h6, 4'h7:`** groups several values in one branch, shorter than four identical lines.

### K49–K54 — The two instances

~~~verilog
alu4_slice u_lo (.a(a[3:0]), .b(bx[3:0]), .cin(ci), .mode(mode), .lop(op[1:0]),
                 .sr_in(so_hi), .f(f_lo), .cout(c4), ...);
alu4_slice u_hi (.a(a[7:4]), .b(bx[7:4]), .cin(c4), .mode(mode), .lop(op[1:0]),
                 .sr_in(ins), .f(f_hi), .cout(c8), .c3(c7), ...);
~~~

- **Named connections `.a(...)`** instead of positional: with 13 ports, a mix-up in the order would be hard to spot and would still compile. With names, the tool reports a typo.
- **The carry chain:** `u_lo.cout` → `c4` → `u_hi.cin`. This is the ripple between the slices, exactly like two 74181 without a 74182. In stage 3 the lookahead takes its place: c4 is then computed from `g_lo | (p_lo & ci)` instead of waited for.
- **The shift chain runs the other way:** `u_hi.sr_out` → `so_hi` → `u_lo.sr_in`. `ins` enters at the top (K39–K42), `so_lo` = A0 drops out at the bottom and becomes C. No loop, see S35.
- **`mode` and `lop` go to both slices alike.** Both always do the same; only data and chains differ. Real bit-slice chips work the same way: control lines in parallel, data and carries in series.
- **Why two instances and not a `generate` loop?** With two slices the loop is longer than the written-out code, and the two ends are special anyway (`ci` at the bottom, `ins` at the top, c7/c8 for the flags only at the top). For 16 or 32 bits, `generate for` with a carry vector would be the right form.

### K56–K57 — C and V

~~~verilog
wire c_flag = (mode == M_SHR) ? so_lo : c8;   // M_LOG: c8 = 0
wire v_flag = (c7 ^ c8) & ~vmask;             // outside M_ADD: c7 = c8 = 0
~~~

- **C has two sources:** when shifting right, the dropped bit A0; otherwise the carry out of bit 7. For LSL/ROL, c8 already is the shifted-out A7, so shifting left needs no case of its own.
- **Logic needs no case:** the slice sets `cout` to 0 in logic mode (default in S39), so C = 0. The comment records this dependency. If someone changes the default in the slice, the testbench notices.
- **V = c7 ⊕ c8:** a signed overflow happens exactly when the carry into the sign bit and the carry out of it differ. Example 7F + 01: a carry goes into bit 7 (c7 = 1), none comes out (c8 = 0), result 80 = −128, V = 1. The equivalent form "both operands have the same sign, the result a different one" would need the inverted B for SUB; the carry form holds for every computation through the adder without a special case.
- **Outside the adder**, c7 and c8 are 0 according to S38–S40, so V = 0. `vmask` switches V off only for LSL/ROL.
- **`wire` with an assignment in the declaration** is shorthand for `wire c_flag; assign c_flag = ...;`.

### K59–K61 — Outputs

~~~verilog
assign r     = {f_hi, f_lo};
assign h     = c4;
assign flags = {f_hi[3], z_hi & z_lo, c_flag, v_flag};
~~~

- `r` assembles the byte from the two nibbles; the concatenation `{}` decides which one is on top.
- **N = `f_hi[3]`**, the top result bit. In two's complement that is the sign.
- **Z = `z_hi & z_lo`**: the byte is zero if both halves are zero. A comparison `r == 0` would be equivalent. The slice form, however, shows how it is done with chips and provides Z per slice for the dashboard.
- **No flag comes from a separate arithmetic unit.** Everything falls out of the adder or the shift chain. That is why the core is smaller than the flat reference, which computes C as a comparison and V as a range check (measurement in [02](02_verilog_deep_dive.md)).

## Why not differently: alternatives at a glance

| Alternative | What it would change | Why not here |
| :--- | :--- | :--- |
| One `case` with `r = a + b`, `r = a - b`, … (flat) | shorter | exists as `alu8_ref`; shows no slices, no c4/c7, no P/G for stage 3. Larger (87 instead of 60 LUTs in Vivado). |
| `assign {c8, r} = a + bx + ci;` without slices | only one adder | c4, c7, P/G/Z per slice are missing; stages 2 and 3 would have no interface. |
| Opcode directly into the slice | slice decodes by itself | the slice would be tied to this instruction set; the 74181 deliberately separates function (S, M) from instruction. |
| `>>` and `<<` instead of right link and A + A | more familiar | `>>` always fills with 0, the core wants to shift in 0, A7 or cin; shifting left through the adder yields C without extra logic. |
| SystemVerilog (`always_comb`, `enum`, `unique case`) | better compile-time checks | the project standard is Verilog-2001 for Icarus, Yosys and netlistsvg; 04 and 11 are Verilog-2001 too. |
| Hand-written sensitivity list | – | error-prone; `@(*)` has been the safe form since Verilog-2001. |
| No defaults, every branch complete | same hardware | 13 branches × 6 signals; one forgotten signal creates a latch. |

## What this example teaches about Verilog

1. `reg` is a language type, not a flip-flop. Only a clocked block decides whether a register is created.
2. Combinational logic: `always @(*)`, blocking `=`, defaults first, every `case` with `default`. Then no latch forms.
3. Always make widths visible (`{1'b0, a}`), especially with `~` and `-`. Verilog extends to the width of the whole expression before the operation.
4. Work with control signals instead of opcodes: one module that does "what" (slice) and one that decides "when" (core). This keeps both small and testable.
5. Avoid combinational loops, even when signals run in both directions: derive outputs to the right only from inputs (`sr_out = a[0]`).
6. Read flags off existing signals (c7, c8, A0) instead of computing them separately. This saves logic and reduces special cases.
7. Every claim here is covered by an exhaustive testbench (`tb_alu4_slice`, `tb_alu8_slice`): with 8 bits you can try all inputs instead of wondering whether a case is missing.
