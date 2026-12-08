<!-- source: ../05_alu8_slice_core_zeile_fuer_zeile.md sha256:0052c2b1b0fd9ad9 -->
# 21_alu8_slice — `alu8_slice_core.v` and `alu4_slice.v` line by line

Purpose of this file: understand **what** each line does, **why** it is written this way and **why not differently**. It is based on HW `0x21010000`. Line numbers refer to `rtl/alu4_slice.v` (**S** for short, so S29 = line 29 of the slice) and `rtl/alu8_slice_core.v` (**K** for short, K56 = line 56 of the core). [02](02_verilog_deep_dive.md) gives the overview of hierarchy, flags and registers; this file is about the code itself. All example values in this file were recomputed with Icarus on the real code.

**Reading tip:** open both source files next to it, with line numbers (`cat -n rtl/alu4_slice.v` or on GitHub). Numbers with prefix `0x`, or without prefix in tables like `7F`, are hexadecimal; four-digit bit patterns like `0111` are binary.

## The idea in one sentence

The slice `alu4_slice` knows no opcodes, only three operating modes (add, logic, shift right). The core `alu8_slice_core` translates each of the 16 opcodes into a few control signals (B input, Cin, shift-in, mode) and builds the flags from the outputs of both slices. The 74181 (S lines, M) and the Am2901 divided the work exactly like this.

As a picture:

~~~
            op, cin                       a, b
              |                             |
      +-------v--------+                    |
      |  core: decoder |  bx, ci, ins, mode |
      |  (K30-K47)     +---------+----------+
      +----------------+         |
                    +------------v-----------+
    ins (top) ----> |  u_hi: bits 7..4       | ---> c8, c7, f_hi
                    +------------^-----------+
                     so_hi |     | c4
                    +------v-----+-----------+
                    |  u_lo: bits 3..0       | <--- ci (bottom)
                    +------------------------+ ---> so_lo, f_lo
              flags N Z C V (K56-K61) from c7, c8, so_lo, f_hi, z_hi, z_lo
~~~

The carry c4 runs from bottom to top, the shift bit `so_hi` from top to bottom. The control signals go to both slices alike.

## Part 1: `alu4_slice.v`

### S1 — `` `timescale 1ns / 1ps ``

~~~verilog
`timescale 1ns / 1ps
~~~

The line has two numbers. The first (`1ns`) is the **time unit**: `#1` in a testbench then means "wait 1 nanosecond". The second (`1ps`) is the **precision**: the simulator rounds all times to picoseconds. This slice has no `#` at all; it is pure logic without delay. The line is still there for a reason that only shows up with several files:

- A `timescale` is a compiler directive (the backtick `` ` `` at the start). It does not apply only to its own file but stays in force until the next `timescale`, even across file boundaries.
- A file without its own directive therefore inherits the one of the file read before it. If the order of the files on the command line changes, the time unit may change too. Icarus warns in this case.
- Synthesis ignores the line completely. Hardware knows no "nanoseconds in the code", only real gate delays.

Hence the project rule: **every** `.v` file starts with the same `timescale`.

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

**What the line does:** it adds the two 4-bit numbers and the carry from the right. The result is 5 bits wide: the lower four bits are the sum, the top bit is the carry to the left (`cout`). Why 5 bits? The largest possible sum is 15 + 15 + 1 = 31 = `1_1111`, which only fits into 5 bits.

**Example** `a = 1011` (11), `b = 0110` (6), `cin = 1`: 11 + 6 + 1 = 18 = `1_0010`. So `sum = 10010`; the slice delivers `f = 0010` and `cout = 1`.

**The notation piece by piece:**

| Part | Meaning |
| :--- | :--- |
| `wire [4:0] sum` | a 5-bit signal named `sum`, bits 4 down to 0 |
| `= ...` in the declaration | shorthand for `wire [4:0] sum; assign sum = ...;` |
| `{1'b0, a}` | concatenation: a 0 placed in front of the 4 bits of `a`, giving 5 bits |
| `1'b0` | number format: **1** bit wide, **b**inary, value **0** |
| `{4'd0, cin}` | four zeros in front of the 1-bit signal `cin`, also giving 5 bits |
| `4'd0` | **4** bits wide, **d**ecimal, value **0** |

**Why `{1'b0, a}` instead of just `a`?** Here `a + b + cin` would also be correct. Before computing, Verilog extends every operand to the width of the widest participant, and the left-hand side `sum` is 5 bits wide. This rule is called **context width**. It has a trap, and that trap is the real reason for the written-out form:

~~~verilog
wire [4:0] s = a + ~b + 1;   // WRONG: ~b is extended to 5 bits and THEN inverted
~~~

Verilog first turns `b = 0011` into `0_0011` (5 bits) and then inverts it to `1_1100`. The extra bit 4 is now 1 and corrupts the carry. Checked with Icarus: the carry is wrong in all 512 cases. With `{1'b0, ~b}`, only `b` is inverted first (`1100`) and then a 0 is placed in front (`0_1100`), as intended. This trap really caused a bug during the development of project 21, found only by the testbench.

**Rule from this:** always write widths visibly, even where not required. Then you never have to wonder whether the context rule is helping or hurting.

### S30 — Helper sum for c3

~~~verilog
wire [3:0] low = {1'b0, a[2:0]} + {1'b0, b[2:0]} + {3'd0, cin};
~~~

**What the line does:** it adds only the lower three bits (`a[2:0]` means bits 2, 1 and 0 of `a`). The result is 4 bits wide, and its top bit `low[3]` is exactly the carry running out of bit 2 into bit 3. That is `c3`.

**What is c3 needed for?** For the core's overflow flag V. V tells whether a **signed** computation overflowed, and you recognise that when the carry **into** the top bit and the carry **out of** the top bit differ (details at K57). For the upper slice, its bit 3 is bit 7 of the whole byte, which is why its `c3` is called `c7` in the core.

**Example** (as above) `a = 1011`, `b = 0110`, `cin = 1`: lower three bits `011` + `110` + 1 = 3 + 6 + 1 = 10 = `1010`. So `low[3] = 1`, a carry runs into bit 3.

**Why not differently?** There is a cheaper way: sum bit 3 is `a[3] ^ b[3] ^ c3`. Rearranged, this gives

~~~verilog
c3 = sum[3] ^ a[3] ^ b[3];   // equivalent, just one XOR instead of a second adder
~~~

In the example: `sum[3] = 0`, `a[3] = 1`, `b[3] = 0`, so `c3 = 1`, the same result. Checked for all 512 inputs. The helper sum was chosen anyway because it states directly what is meant ("carry out of the lower three bits") instead of requiring an arithmetic trick. Synthesis recognises the parts it shares with `sum` and builds nothing twice. In the gate model of stage 2, c3 then simply falls out as an intermediate carry.

### S32–S33 — Group propagate and generate

~~~verilog
assign p = &pi;
assign g = gi[3] | (pi[3] & gi[2]) | (&pi[3:2] & gi[1]) | (&pi[3:1] & gi[0]);
~~~

S27–S28 stated for **each single column** whether it generates a carry (`gi`) or passes it on (`pi`). S32–S33 make the same statement for the **whole slice** as a block of four columns. That way four columns can be treated like one big column.

**`p` = the whole slice passes on.** A carry from the right only comes out on the left again if **every** one of the four columns passes it on. `&pi` is the **reduction AND**: an `&` in front of a vector combines all of its bits, so `&pi` is `pi[3] & pi[2] & pi[1] & pi[0]`.

**`g` = the slice generates a carry itself.** That happens when some column generates one **and** all columns to its left pass it on to the output. The four terms of the formula are exactly these four possibilities:

| Term | Meaning |
| :--- | :--- |
| `gi[3]` | column 3 generates a carry itself; it is out immediately |
| `pi[3] & gi[2]` | column 2 generates, column 3 passes it on |
| `&pi[3:2] & gi[1]` | column 1 generates, columns 3 and 2 pass it on |
| `&pi[3:1] & gi[0]` | column 0 generates, columns 3, 2 and 1 pass it on |

`&pi[3:2]` is again the reduction AND, this time only over bits 3 and 2.

**So for the whole slice:**

~~~
cout = g | (p & cin)      same form as c[i+1] = gi | (pi & c[i]) for one column
~~~

**Three examples:**

| `a` | `b` | `pi` | `gi` | `p` | `g` | `cout` | Check |
| :---: | :---: | :---: | :---: | :---: | :---: | :--- | :--- |
| 0111 | 0001 | 0110 | 0001 | 0 | 0 | 0, whatever `cin` | 7 + 1 (+1) ≤ 15 |
| 1001 | 0111 | 1110 | 0001 | 0 | 1 | 1, whatever `cin` | 9 + 7 = 16 |
| 1010 | 0101 | 1111 | 0000 | 1 | 0 | equal to `cin` | 10 + 5 + cin = 15 or 16 |

In the second example column 0 generates the carry and columns 1 to 3 pass it through: the last term of the formula. In the third example no column generates anything, but all pass on: the slice is an open gate for `cin`.

**Why this matters.** The 74182 receives only `p` and `g` from each slice and computes the carry into the next slice from them **without** waiting until the lower slice has finished adding. With two slices that saves little; with eight slices (32 bits) it saves a lot. `tb_alu4_slice` checks this for all inputs (`cout == g | (p & cin)`), and stage 3 measures it.

**Why independent of the mode?** `p` and `g` depend only on `a` and `b`, not on `mode`. A real 74182 sits outside on the wires and does not know what the slice is doing. In logic mode `p`/`g` are therefore meaningless but harmless: the core reads no carry in logic mode. For `AND F0, 3C`, for example, the dashboard shows `G_hi = 1`, although nothing is being added.

### S34 — Zero detect per slice

~~~verilog
assign z = (f == 4'd0);
~~~

**What the line does:** `f == 4'd0` compares the result with 0000. In Verilog a comparison always yields 1 bit: 1 for true, 0 for false. So `z = 1` exactly when all four result bits are 0.

**What hardware is behind it:** a NOR over four bits, i.e. "none of the bits is 1". You could also write `assign z = ~|f;` (`|f` is the reduction OR, `~` the negation). The comparison with 0 is easier to read and yields the same circuit.

**Important:** what is checked is the **result** `f`, not the inputs, and in every mode. That is why Z is also correct after AND, shifting or NOT.

**From nibble to byte:** the core ANDs both `z` (`z_hi & z_lo`, K61): the byte is zero if both halves are zero. On the 74181 this needed no extra gate: its A=B output is an **open-collector** output, which can only pull to 0 but cannot actively drive 1. If you connect such outputs of several chips together and with a resistor to the supply, the line is 1 only when **all** of them let go. That is an AND made of plain wire (wired-AND).

### S35 — `sr_out = a[0]`

~~~verilog
assign sr_out = a[0];
~~~

**What the line does:** it passes the lowest bit of input `a` to the outside. When shifting right, exactly this bit drops out at the bottom; via `sr_out` it moves into the right-hand neighbour slice (where it enters at the top via `sr_in`) or, for the lowest slice, into the C flag.

**Why from `a` and not from the result `f`?** This is the most important property of this line. Between the two slices, signals run in **both** directions:

~~~
u_lo --- c4 (carry) ----------------> u_hi       from bottom to top
u_lo <-- so_hi (shift bit) ---------- u_hi       from top to bottom
~~~

If `sr_out` were derived from `f`, a circle would form: `u_lo` computes c4, `u_hi` computes its `f` with it, `sr_out` would come from that, go back to `u_lo`, which recomputes its `f`, and so on. Such a circle without a flip-flop is called a **combinational loop**. It can oscillate or hold a state like a latch. Vivado reports it as an error, and simulators can spin in it forever.

Because `sr_out` depends only on `a`, and `a` is an input that does not depend on the result, there is no circle. In addition, `sr_out` is valid in **every** mode, including when adding: it is simply a wire from `a[0]` to the outside, without any logic.

### S37–S58 — The behavioral block

~~~verilog
always @(*) begin
    f    = 4'd0;                 // S38  defaults
    cout = 1'b0;                 // S39
    c3   = 1'b0;                 // S40
    case (mode)                  // S41
        2'd0: begin              // S42  adder
            f    = sum[3:0];
            cout = sum[4];
            c3   = low[3];
        end
        2'd1: begin              // S47  logic
            case (lop)
                2'd0: f = a & b;
                2'd1: f = a | b;
                2'd2: f = a ^ b;
                default: f = ~a;
            endcase
        end
        2'd2: f = {sr_in, a[3:1]};   // S55  shift right
        default: f = 4'd0;           // S56  mode 3, unused
    endcase
end
~~~

This block is the heart of the slice: a multiplexer that selects one of three results depending on `mode`. Line by line:

**S37 `always @(*) begin`**
- `always` means: this block is executed again and again, not just once.
- `@(...)` is the **sensitivity list**: the block runs anew every time one of the signals listed there changes.
- `*` means "all signals read in the block". Here those are `mode`, `lop`, `a`, `b`, `sum`, `low` and `sr_in`. The simulator builds the list itself.
- In the past the list was written by hand, e.g. `@(a or b or mode)`. If a signal is missing (for example `sr_in`), the simulation continues with an old value but the hardware does not: simulation and chip behave differently. `@(*)` has existed since Verilog-2001 and prevents exactly this error.

**S38–S40, defaults**
- Before the `case` decides, every output gets a value: `f = 0`, `cout = 0`, `c3 = 0`.
- Assignment with `=` is called **blocking**: the lines are executed in order, and a later assignment overwrites an earlier one. In adder mode `f = 4'd0` is therefore immediately replaced by `f = sum[3:0]`.
- The purpose: every signal has a value in **every** case. In logic mode, for example, the `case` does not assign `cout` at all; without S39 `cout` would get no new value there. For synthesis "no new value" means: keep the old one. That needs storage, so it builds a **latch** (see the table at S12–S26). The build check `Latches = 0` would then abort.
- A side effect the core relies on: in logic and shift mode, `cout` and `c3` are guaranteed 0. K56–K57 (C and V) build on this.

**S41 `case (mode)`**
- Compares `mode` with the values of the branches in turn and executes the first match. In hardware this becomes a multiplexer: all three results (sum, logic, shift) are computed at the same time; `mode` only selects which one gets through to `f`.
- `2'd0` is the value 0 as a 2-bit number, matching the width of `mode`.

**S42–S46, adder (`mode 0`)**
- `begin … end` groups several statements into one branch (like curly braces in C).
- `f = sum[3:0]` takes the lower four bits of the sum, `cout = sum[4]` the fifth, `c3 = low[3]` the carry into bit 3. The actual computation already happens in S29–S30; here it is only selected.

**S47–S54, logic (`mode 1`)** with a second `case` over `lop`:

| `lop` | Line | Function | Example `a = 1100`, `b = 1010` |
| :---: | :--- | :--- | :---: |
| 0 | `f = a & b` | AND: 1 where both are 1 | 1000 |
| 1 | `f = a \| b` | OR: 1 where at least one is 1 | 1110 |
| 2 | `f = a ^ b` | XOR: 1 where they differ | 0110 |
| 3 (`default`) | `f = ~a` | NOT: every bit of `a` flipped, `b` ignored | 0011 |

- The operators `&`, `|`, `^`, `~` work **bitwise**: bit 0 with bit 0, bit 1 with bit 1 and so on. There is no carry between the bits, so `cout` stays at its default 0.
- **Why `default` instead of `2'd3`?** With two bits there are only four values. In simulation, however, `lop` can also be `x` (unknown) or `z` (not driven), for example right after start. `default` also catches these cases, and it is certain that every case is covered.

**S55, shift right (`mode 2`)**
- `{sr_in, a[3:1]}` is a **concatenation**: the bit `sr_in` on top, below it bits 3, 2, 1 of `a`. Bit 0 of `a` is missing; it drops out and continues via `sr_out` (S35).
- Example: `a = 1011`, `sr_in = 1` gives `f = 1_101` = `1101`, and `sr_out = 1`.
- **Why not `f = a >> 1`?** The operator `>>` always shifts in a 0 at the top. Depending on the instruction, the core wants to shift in 0 (LSR), the sign bit (ASR) or the carry (ROR), and between the slices the bit of the neighbouring slice. With the concatenation, the core decides via `sr_in` what comes in.

**S56, `default: f = 4'd0`**
- `mode = 3` is never used. The branch is still there so that the `case` is complete: simulation and hardware are guaranteed to do the same, even for an unexpected value. Because of S38 it would strictly be redundant; it makes the intention explicitly visible, though.

## Part 2: `alu8_slice_core.v`

### K1–K9 — Header comment

~~~verilog
// alu8_slice_core.v - 8-Bit-ALU aus zwei alu4_slice (Stufe 1, Ripple zwischen den Scheiben)
// Opcodes wie 04_alu_8bit. Fast alles laeuft ueber den Addierer der Scheiben,
// umgeschaltet werden nur B-Eingang und Cin (wie die S-Leitungen des 74181):
//   ADD B,0  ADC B,cin  SUB ~B,1  SBC ~B,cin  LSL A,0  ROL A,cin
//   INC 00,1  DEC FF,0  PASS 00,0
// LSR/ASR/ROR ueber die Rechtsverbindung (Einschub 0 / A7 / cin), C = A0.
// V = c7 ^ c8 der oberen Scheibe, bei LSL/ROL maskiert (wie 04).
// upd = Schreibmaske N Z C V (Spalte "Betroffene Flags" der Spezifikation 04).
~~~

Line by line:

- **K2 "from two alu4_slice … ripple between the slices":** the core puts two slices together. "Ripple" means: the carry of the lower slice runs into the upper one, so the upper one waits for the lower one. The counterpart is the lookahead of stage 3.
- **K3 "opcodes as in 04_alu_8bit":** the same 16 instruction numbers and flags as in the earlier project 04. That is why 04 can serve as the reference in the test.
- **K3–K4 "only the B input and Cin are switched":** the basic idea: the adder always stays the same; only what goes into it changes.
- **K5–K6 the short forms:** each entry means "B input, Cin". `SUB ~B,1` means: `~B` (B inverted) goes to the B input, Cin is 1. `LSL A,0` means: **A** itself goes to the B input, so A + A is computed. `INC 00,1`: B input 00, Cin 1, so A + 1.
- **K7:** the three right-shift instructions do not go through the adder but through the shift link. At the top, 0, A7 or cin is shifted in depending on the instruction; the dropped A0 becomes the C flag.
- **K8:** the V flag comes from two carries of the upper slice; for LSL and ROL it is switched off ("masked"), because the 04 specification says so.
- **K9:** `upd` tells which flags this instruction may change. In the 04 specification this is the column "affected flags".

Abbreviations in the core:

| Short form | Meaning |
| :--- | :--- |
| `op` | opcode, the 4-bit instruction number 0 to F |
| `r` | result, the 8-bit result |
| N, Z, C, V | negative (bit 7 set), zero (result 0), carry (unsigned carry), overflow (signed overflow) |
| `upd` | update mask: which flags a CPU would take over after this instruction |
| `h` | half carry, the carry between the slices (C4) |
| `bx` | the B input as it really arrives at the slices (B, ~B, A, 00 or FF) |
| `ci` | carry into the lower slice |
| `ins` | insert, the bit that enters the upper slice at the top when shifting right |
| `vmask` | switches V off (LSL, ROL) |
| c4, c7, c8 | carries into bit 4, into bit 7 and out of bit 7 |
| `so_lo`, `so_hi` | shift out of the lower or upper slice |
| `_lo`, `_hi` | lower slice (bits 3–0) or upper slice (bits 7–4) |

### K10–K21 — Ports

~~~verilog
module alu8_slice_core (
    input  wire [7:0] a,
    input  wire [7:0] b,
    input  wire [3:0] op,
    input  wire       cin,
    output wire [7:0] r,
    output wire [3:0] flags,   // {N, Z, C, V}
    output reg  [3:0] upd,     // {N, Z, C, V}
    output wire       h,       // Uebertrag zwischen den Scheiben (C4)
    output wire       p_lo, g_lo, p_hi, g_hi,
    output wire       z_lo, z_hi
);
~~~

- **K10 `module … (`:** start of the module definition. Everything up to `endmodule` (K62) belongs to it. The list in parentheses contains the connections to the outside, like the pins of a chip.
- **K11–K14, inputs:** two 8-bit operands, the 4-bit opcode and a single bit `cin` (the carry coming from outside, e.g. a CPU's C flag for ADC). All inputs are `wire` because they are driven from outside.
- **K15 `r`:** the result, 8 bits.
- **K16 `flags`** as one 4-bit vector `{N, Z, C, V}` instead of four separate wires: the order is the same as in the FLAGS register and in 04. The AXI part can therefore write the vector into the register unchanged, without reordering bits.
- **K17 `upd` as `output reg`:** `upd` gets its value in the same `always` block as the decoding (K31–K45), so it must be `reg`. As with the slice, no register is created.
- **K18 `h` = C4:** the carry between the slices, i.e. from bit 3 to bit 4. This is exactly the **half-carry flag** of the Intel 8080 and the Z80 (H or AC there). Those CPUs need it for the `DAA` instruction (decimal adjust accumulator): when computing with BCD numbers, where each nibble is a decimal digit 0–9, `DAA` corrects the result when a nibble has gone past 9, and for that it must know whether a carry came out of the lower nibble. Here the signal comes for free, because the slice boundary lies exactly there.
- **K19–K20 `p_lo` … `z_hi`:** propagate, generate and zero of both slices. They go to the dashboard (the slice view shows them) and later to the 74182 in stage 3. For the 8-bit result the core itself needs only `z_lo` and `z_hi` (for Z).

### K22 — `localparam`

~~~verilog
localparam [1:0] M_ADD = 2'd0, M_LOG = 2'd1, M_SHR = 2'd2;
~~~

**What the line does:** it gives names to the three operating modes of the slice. Instead of `mode = 2'd2` the code says `mode = M_SHR` ("mode shift right"). This makes the code readable and prevents typos in numbers.

Verilog has three ways to name constants, and here is why it is `localparam`:

| Form | Effect | Why not / why |
| :--- | :--- | :--- |
| `` `define M_SHR 2'd2 `` | text substitution before compiling, applies globally to all files read afterwards | can collide with the same name in another file; the error then shows up somewhere completely different |
| `parameter M_SHR = 2'd2` | applies inside the module, but can be overridden from outside when instantiating | the encoding has to match `alu4_slice`; nobody should be able to change it from outside |
| `localparam M_SHR = 2'd2` | applies only inside the module, cannot be changed from outside | **chosen** |

- **`[1:0]`** gives the width: 2 bits, exactly like `mode`. So `mode == M_SHR` (K56) compares two values of equal width, and the context rule from S29 cannot strike.
- **`M_ADD = 0` is deliberate.** The default in K31 is then "adder". PASS (A + 0) and all arithmetic instructions therefore need no assignment of `mode` of their own.

### K24–K28 — Internal signals

~~~verilog
reg  [7:0] bx;
reg        ci, ins, vmask;
reg  [1:0] mode;
wire [3:0] f_lo, f_hi;
wire       c4, c8, c7, so_lo, so_hi, c3_lo;
~~~

Signals that are only needed inside, i.e. no connections to the outside.

- **K24–K26, `reg`:** `bx`, `ci`, `ins`, `vmask`, `mode` get their values in the `always` block of the decoding (K30–K47), hence `reg`. In hardware that is one multiplexer per signal, controlled by `op`.
- **K27–K28, `wire`:** these signals are driven by the outputs of the two slices (K49–K54), hence `wire`.
- **The names c4, c7, c8** are chosen from the point of view of the whole byte: c4 = carry **into** bit 4 (between the slices), c7 = carry **into** bit 7, c8 = carry **out of** bit 7. For the upper slice, c7 is its own `c3`. With these names the flag formulas K56–K57 read the way you find them in textbooks.
- **`c3_lo`** is the carry into bit 3 of the lower slice. It is connected but never read; synthesis removes the corresponding logic. It is there so that both instances connect all ports the same way. A port left open would look like an oversight, and some tools then warn.

### K30–K47 — The decoding

~~~verilog
always @(*) begin
    bx = b; ci = 1'b0; ins = 1'b0; vmask = 1'b0; mode = M_ADD; upd = 4'b1100;
    case (op)
        4'h0: begin                         upd = 4'b1111; end
        4'h1: begin ci = cin;               upd = 4'b1111; end
        4'h2: begin bx = ~b; ci = 1'b1;     upd = 4'b1111; end
        4'h3: begin bx = ~b; ci = cin;      upd = 4'b1111; end
        4'h4, 4'h5, 4'h6, 4'h7: mode = M_LOG;
        4'h8: begin bx = a; vmask = 1'b1;   upd = 4'b1110; end
        4'h9: begin mode = M_SHR;           upd = 4'b1110; end
        4'hA: begin mode = M_SHR; ins = a[7]; upd = 4'b1110; end
        4'hB: begin bx = a; ci = cin; vmask = 1'b1; upd = 4'b1110; end
        4'hC: begin mode = M_SHR; ins = cin; upd = 4'b1110; end
        4'hD: begin bx = 8'h00; ci = 1'b1;  upd = 4'b1111; end
        4'hE: begin bx = 8'hFF;             upd = 4'b1111; end
        default: bx = 8'h00;                // 4'hF PASS: A + 0 + 0
    endcase
end
~~~

This is the **instruction decoder**: it translates the instruction number `op` into the six control signals. It computes nothing itself.

**K31, defaults.** As in the slice, every signal gets a value first, so that no latch forms. There is a second benefit: each `case` branch names only what is **different** from the default. The default describes "add A + B without carry, N and Z may change":

| Default | Meaning |
| :--- | :--- |
| `bx = b` | B unchanged to the slices |
| `ci = 1'b0` | no carry from outside |
| `ins = 1'b0` | a 0 at the top when shifting right |
| `vmask = 1'b0` | do not switch off V |
| `mode = M_ADD` | adder |
| `upd = 4'b1100` | bits {N, Z, C, V} = {1, 1, 0, 0}: only N and Z are taken over |

**How the numbers are written:** `4'h2` means 4 bits wide, **h**exadecimal, value 2. `8'hFF` is 8 bits, value FF = 255. `4'b1110` is 4 bits, binary. The width is always given so that it matches the width of the signal.

**What each opcode sets** (dashes = default, without effect in that mode):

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

The individual cases, each with a recomputed example:

**ADD and ADC (K33, K34).** ADD changes only `upd`; everything else is already the default. ADC additionally uses `cin` as carry: this is how you add numbers wider than 8 bits, byte by byte, with the carry of the lower byte going into the upper one. Example `ADD 7F + 01` = 80: result −128 signed, hence N = 1 and V = 1, but C = 0.

**SUB (K35): A − B = A + ~B + 1.** In two's complement, −B is the same as "flip all bits of B and add 1". The flipping (`~b`) is called the **ones' complement**; the missing 1 comes in via `ci = 1'b1`. So the same adder also computes subtractions; there is no subtractor. Example `05 − 03`: `bx = ~03 = FC`, and 05 + FC + 1 = 1_02. Result 02, and the dropped bit c8 = 1 becomes C = 1. The other way round, `03 − 05`: 03 + FA + 1 = 0_FE, result FE (= −2), C = 0. **So C = 1 means "no borrow"**, C = 0 means "a borrow was needed". That is the convention of the 6502 and ARM. Project 11 and x86 do it exactly the other way round (C = 1 means borrow), see [02](02_verilog_deep_dive.md).

**SBC (K36): `ci = cin` instead of 1.** With the convention "C = no borrow", a set carry is exactly the +1 that SUB needs. For a 16-bit subtraction you do SUB on the lower byte and SBC on the upper byte with the C of the lower byte: if there was no borrow below (C = 1), the upper byte computes a normal SUB; if there was one (C = 0), the upper byte comes out 1 less. Example `SBC 05 − 03` with cin = 0: 05 + FC + 0 = 1_01, result 01, i.e. 5 − 3 − 1.

**Logic (K37): `4'h4, 4'h5, 4'h6, 4'h7: mode = M_LOG;`** Several values, separated by commas, share one branch. Which logic function is selected by `lop = op[1:0]` at the slices (K49, K52): opcodes 4–7 have exactly 00, 01, 10, 11 in their lower two bits, i.e. AND, OR, XOR, NOT in the order of S48–S52. The 04 opcode table is laid out so that decoding costs almost nothing. Real CPUs are full of such assignments. Example with `A = F0`, `B = 3C`: AND 30, OR FC, XOR CC, NOT 0F.

**LSL (K38): `bx = a`, i.e. A + A.** Doubling a number means shifting it one position to the left. The dropped bit 7 is the carry c8 and automatically becomes C. Example `LSL C0` = 1_80: result 80, C = 1. A separate left shifter is unnecessary; the 74181 knows this function as "A plus A".

**`vmask` for LSL and ROL.** Arithmetically, A + A yields a V when the sign bit changes, for example `LSL 40` = 80. But the 04 specification says LSL and ROL do not change V. So `vmask = 1` switches V off, and `upd = 1110` additionally says that V is not taken over. The 68000 does it differently: its ASL reports in V whether the sign changed. Both are a choice, not a necessity.

**ROL (K41): like LSL, but `ci = cin`.** The carry is shifted in at the bottom, bit 7 drops into the carry at the top. This is how you rotate over several bytes. Example `ROL 81` with cin = 1: 81 + 81 + 1 = 1_03, result 03, C = 1.

**LSR, ASR, ROR (K39, K40, K42): `mode = M_SHR` and `ins`.** An adder can only shift left, because the carry runs upward. For right there is the separate shift link. The core only decides what enters the top of the upper slice:

| Instruction | `ins` | Example | Result | C |
| :--- | :--- | :--- | :--- | :---: |
| LSR (logical) | 0 | `31` = 0011_0001 | `18` = 0001_1000 | 1 |
| ASR (arithmetic) | `a[7]` | `90` = 1001_0000 | `C8` = 1100_1000 | 0 |
| ROR (rotate) | `cin` | `31` with cin = 1 | `98` = 1001_1000 | 1 |

ASR shifts the sign bit back in so that a negative number stays negative: 90 = −112, C8 = −56, i.e. a division by 2. ROR is a rotate **through** the carry, as on the 6502.

**INC (K43) and DEC (K44).** INC: `bx = 00`, `ci = 1`, i.e. A + 0 + 1. DEC: `bx = FF`, `ci = 0`, i.e. A + FF. In two's complement FF is −1, so A + FF = A − 1. **No** ~B is involved here. The flags at the edges:

| Instruction | A | Result | N | Z | C | V |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| INC | 7F | 80 | 1 | 0 | 0 | 1 |
| INC | FF | 00 | 0 | 1 | 1 | 0 |
| DEC | 00 | FF | 1 | 0 | 0 | 0 |
| DEC | 80 | 7F | 0 | 0 | 1 | 1 |

For DEC, C is 0 only at A = 00 (a borrow happens there), and V is set only at A = 80. For INC, V is set exactly at A = 7F, C at A = FF.

**PASS (K45): `default: bx = 8'h00;`.** A + 0 + 0 yields A unchanged; Z and N are right by themselves, C and V are 0. PASS is the only case without an `upd` assignment of its own, so the default NZ applies. `default` instead of `4'hF` also catches unknown values (`x`) in simulation.

**Why `case` and not `if … else if`?** All cases exclude each other. `case` describes a multiplexer in which no case has priority. An `if` chain would describe a ranking ("first check whether ADD, otherwise whether ADC …") that does not exist here, and it reads worse with 16 cases.

### K49–K54 — The two instances

~~~verilog
alu4_slice u_lo (.a(a[3:0]), .b(bx[3:0]), .cin(ci), .mode(mode), .lop(op[1:0]),
                 .sr_in(so_hi), .f(f_lo), .cout(c4), .c3(c3_lo), .p(p_lo), .g(g_lo),
                 .z(z_lo), .sr_out(so_lo));
alu4_slice u_hi (.a(a[7:4]), .b(bx[7:4]), .cin(c4), .mode(mode), .lop(op[1:0]),
                 .sr_in(ins), .f(f_hi), .cout(c8), .c3(c7), .p(p_hi), .g(g_hi),
                 .z(z_hi), .sr_out(so_hi));
~~~

**What the lines do:** they build in two copies ("instances") of the module `alu4_slice` and wire them up. `alu4_slice` is the module name (the blueprint); `u_lo` and `u_hi` are the names of the two copies (like two chips of the same type on a board). The prefix `u_` is a common convention for "unit".

**Named connections.** `.a(a[3:0])` means: port `a` of the slice is connected to signal `a[3:0]` of the core. In front of the parentheses is the slice's port name, inside them the core's signal. The alternative would be to list only the signals in the right order. With 13 ports, a mix-up would be hard to spot and would still compile without error. With names, the tool reports a typo immediately.

**How the two slices are connected:**

| Port | `u_lo` (bits 3–0) | `u_hi` (bits 7–4) | Meaning |
| :--- | :--- | :--- | :--- |
| `a`, `b` | `a[3:0]`, `bx[3:0]` | `a[7:4]`, `bx[7:4]` | each slice gets its nibble |
| `cin` | `ci` from the decoder | `c4` = `cout` of `u_lo` | **carry chain**, from bottom to top |
| `sr_in` | `so_hi` = `sr_out` of `u_hi` | `ins` from the decoder | **shift chain**, from top to bottom |
| `mode`, `lop` | same | same | both always do the same |
| `cout` | `c4` | `c8` | carry out of the slice |
| `c3` | `c3_lo` (unused) | `c7` | carry into the top bit |
| `sr_out` | `so_lo` → C flag | `so_hi` → `u_lo` | dropped bit |

**Example `SUB 05 − 03`** traced through both slices (`bx = FC`, `ci = 1`):
- `u_lo`: 5 + C + 1 = 18 = `1_0010`, so `f_lo = 2`, `c4 = 1`.
- `u_hi`: 0 + F + c4 = 0 + 15 + 1 = 16 = `1_0000`, so `f_hi = 0`, `c8 = 1`. A carry also ran into the top position: `c7 = 1`.
- Result `r = 02`, C = c8 = 1, V = c7 ^ c8 = 0.

**The carry chain is the ripple.** `u_hi` can only finish computing once `c4` from `u_lo` is settled. Two 74181 without a 74182 are connected exactly like this. In stage 3 the lookahead takes this place: c4 is then computed from `g_lo | (p_lo & ci)` instead of waited for.

**The shift chain runs the other way**, without a loop (see S35). Example `LSR 31`: `u_hi` passes `so_hi = a[4] = 1` down, `u_lo` computes `f_lo = {1, 000} = 1000` with it, and `so_lo = a[0] = 1` becomes C.

**Why two instances and no loop?** With `generate for`, Verilog can create any number of instances in a loop. With two slices the loop would be longer than the written-out code, and the two ends are special anyway: `ci` at the bottom, `ins` at the top, c7/c8 for the flags only at the top. For 16 or 32 bits, `generate for` with a vector for the carries would be the right form.

### K56–K57 — C and V

~~~verilog
wire c_flag = (mode == M_SHR) ? so_lo : c8;   // M_LOG: c8 = 0
wire v_flag = (c7 ^ c8) & ~vmask;             // ausserhalb M_ADD: c7 = c8 = 0
~~~

**The notation:** `wire c_flag = …;` is shorthand for `wire c_flag; assign c_flag = …;`. The operator `condition ? x : y` is the **conditional operator** (as in C): if the condition is true, `x` applies, otherwise `y`. In hardware it is a 2:1 multiplexer.

**K56, the carry C has two sources:**
- When shifting right (`mode == M_SHR`), C is the bit that dropped out at the bottom: `so_lo`, i.e. A0.
- Otherwise C is the carry out of bit 7: `c8`. This covers all arithmetic instructions and also LSL/ROL, because there c8 is exactly the A7 shifted out on the left.
- For the logic instructions `c8` is always 0, because the slice sets `cout = 0` in logic mode (default in S39). That is why logic needs no case of its own. The comment `// M_LOG: c8 = 0` records this dependency: if someone changes the default in the slice, the testbench catches it.

**K57, the overflow flag V.** A signed overflow happens exactly when the carry **into** the sign bit (c7) and the carry **out of** it (c8) differ. Why? The sign bit is bit 7. If a carry goes in but none comes out, two positive numbers have produced a set bit 7: the result has wrongly become negative. If none goes in but one comes out, two negative numbers have wrongly produced a positive one. In both cases c7 ≠ c8, and `c7 ^ c8` (XOR) is 1 exactly then.

| Computation | c7 | c8 | V | Interpretation |
| :--- | :---: | :---: | :---: | :--- |
| `7F + 01` = 80 | 1 | 0 | 1 | 127 + 1 gives −128: overflow |
| `FF + 01` = 00 | 1 | 1 | 0 | −1 + 1 = 0: correct, only C = 1 |
| `05 − 03` = 02 | 1 | 1 | 0 | correct |
| `80 − 01` (DEC 80) = 7F | 0 | 1 | 1 | −128 − 1 gives +127: overflow |

There is an equivalent form often found in textbooks: "both operands have the same sign, the result a different one". For SUB you would have to look at the inverted B. The carry form, in contrast, holds for every computation through the adder without a special case.

- `& ~vmask` switches V off for LSL and ROL.
- Outside the adder (logic, shifting), `c7` and `c8` are 0 according to S38–S40, so V = 0 as well. The comment documents this.

### K59–K61 — Outputs

~~~verilog
assign r     = {f_hi, f_lo};
assign h     = c4;
assign flags = {f_hi[3], z_hi & z_lo, c_flag, v_flag};
~~~

- **K59 `r = {f_hi, f_lo}`:** the concatenation assembles the byte from two nibbles. Whatever comes first goes on top: `f_hi` forms bits 7–4, `f_lo` bits 3–0. If you swap the two, the result is twisted within the byte, and the test catches the error at once.
- **K60 `h = c4`:** passes the carry between the slices to the outside as half carry (see K18). Example `ADD 3C + 0F` = 4B: C + F overflows in the lower slice, so h = 1, although the whole byte has no carry (C = 0).
- **K61 `flags`**, bit by bit:

| Bit | Expression | Flag | Meaning |
| :---: | :--- | :--- | :--- |
| 3 | `f_hi[3]` | N | top result bit = sign in two's complement |
| 2 | `z_hi & z_lo` | Z | both nibbles zero, so the whole byte (see S34) |
| 1 | `c_flag` | C | from K56 |
| 0 | `v_flag` | V | from K57 |

`r == 8'd0` would be equivalent for Z. The slice form shows how it is done with chips and provides Z per slice for the dashboard.

**No flag comes from a separate arithmetic unit.** Everything falls out of the adder or the shift chain (c7, c8, so_lo, f_hi, z_lo, z_hi). That is why the core is smaller than the flat reference `alu8_ref`, which computes C as a comparison and V as a range check: 60 versus 87 LUTs in Vivado (measurement in [02](02_verilog_deep_dive.md)).

## Why not differently: alternatives at a glance

| Alternative | What it would look like | What would change | Why not here |
| :--- | :--- | :--- | :--- |
| Flat, one `case` with `r = a + b`, `r = a - b`, … | one line per instruction | shorter, readable at once | Exists as `alu8_ref`. Shows no slices, no c4/c7, no P/G for stage 3; every flag needs its own logic, hence larger (87 instead of 60 LUTs). |
| One adder without slices | `assign {c8, r} = a + bx + ci;` | less code | c4, c7 and P/G/Z per slice are missing; stages 2 and 3 would have no interface to swap in. |
| Opcode directly into the slice | the slice gets `op` instead of `mode`/`lop` | the core becomes smaller | the slice would be tied to this instruction set. The 74181 deliberately separates function (S, M) from instruction. |
| Shift operators | `r = a >> 1`, `r = a << 1` | more familiar | `>>` always fills with 0; the core wants to shift in 0, A7 or cin. Shifting left through the adder yields C without extra logic. |
| SystemVerilog | `always_comb`, `logic`, `enum`, `unique case` | the tool checks more (e.g. `always_comb` warns about latches) | the project standard is Verilog-2001 for Icarus, Yosys and netlistsvg; 04 and 11 are Verilog-2001 too. |
| Hand-written sensitivity list | `always @(a or b or op)` | – | a forgotten signal makes simulation and hardware diverge; `@(*)` has been the safe form since Verilog-2001. |
| No defaults | every branch assigns all 6 signals | same hardware | 13 branches × 6 signals = 78 assignments; one forgotten signal creates a latch. |

## What this example teaches about Verilog

1. **`reg` is a language type, not a flip-flop.** It only says that the signal is assigned in an `always` block. Whether storage is created is decided solely by the form of the block: clock edge gives a flip-flop, complete `@(*)` gives gates, incomplete `@(*)` a latch.
2. **Write combinational logic cleanly:** `always @(*)`, blocking `=`, defaults for all outputs first, every `case` with `default`. Then no latch forms, and simulation and hardware agree.
3. **Always make widths visible** (`{1'b0, a}`, `4'd0`, `8'hFF`), especially with `~` and `-`. Verilog extends to the width of the whole expression before the operation, and that can silently corrupt a result.
4. **Work with control signals instead of opcodes.** One module does something (the slice: add, logic, shift), another decides what is done (the core). This keeps both small, swappable and testable on their own.
5. **Avoid combinational loops**, even when signals run in both directions: derive signals that go back only from inputs (`sr_out = a[0]`), never from results.
6. **Read flags off existing signals** (c7, c8, A0) instead of computing them separately. This saves logic and reduces special cases.
7. **Test exhaustively where you can.** Every claim here is covered by a testbench (`tb_alu4_slice`, `tb_alu8_slice`). With 8 bits you can try all 2 million inputs instead of wondering whether a case is missing.
