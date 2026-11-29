# Icarus-Testbench & Verifikation: `tb/tb_jk_flipflop.v` — Detaillierte Analyse

## 1. Aufgabe der Testbench

`tb/tb_jk_flipflop.v` ist eine selbstprüfende (**self-checking**) Verilog-Testbench für **Icarus Verilog** (`iverilog -g2012 -Wall` + `vvp`). Sie verifiziert das gesamte Peripheral — also `axi_jk_flipflop` **gemeinsam** mit dem darin instanziierten `jk_flipflop_core` — noch bevor Vivado gestartet wird. Zusätzlich zeichnet sie über `$dumpfile("out/jk_flipflop.vcd")` alle internen Signale für eine optionale Detailanalyse in GTKWave auf.

## 2. Wieso und Warum — Aufbau der Teststrategie

### 2.1 Echte AXI4-Lite-Transaktionen statt direkter Kern-Stimulation

Man könnte `jk_flipflop_core` isoliert testen. Wir testen jedoch bewusst die Top-Ebene `axi_jk_flipflop` über eigene Verilog-Tasks `axi_write(addr, data)` und `axi_read(addr, data)`:
* **Vollständige End-to-End-Abdeckung:** Neben der JK-Wahrheitstabelle werden automatisch alle AXI4-Lite-Handshakes (`AWVALID/AWREADY`, `WVALID/WREADY`, `BVALID/BREADY`, `ARVALID/ARREADY`, `RVALID/RREADY`), die Register-Bitpositionen, die W1P-Auto-Clear-Pulse und die Statistikzähler geprüft.
* **Zeitersparnis vor Vivado:** Ein Fehler im Bit-Offset (z. B. `step` auf falschem Bit) oder im Timing zwischen Write und Status-Read fällt in weniger als einer Sekunde in Icarus auf — nicht erst nach einem 15-minütigen Vivado-Implementierungslauf auf dem Zynq-Board.

### 2.2 Warum 2 Takte Wartezeit nach `axi_write`?

Am Ende des Tasks `axi_write` wartet die Testbench `repeat (2) @(posedge aclk);`. Der Grund liegt in der zweistufigen synchronen Pipeline:
1. Im Takt der AXI-Schreibannahme (`slv_reg_wren`) wird z. B. `step_pulse <= 1'b1` oder `reg_preset <= 1'b1` übernommen.
2. Im darauffolgenden Takt wertet `jk_flipflop_core` dieses Signal aus und aktualisiert `q_reg`, `qn_reg`, `last_op` sowie `clk_cnt`/`toggle_cnt`.

In realer Software über Linux `/dev/mem` liegen ohnehin Dutzende bis Hunderte $100\text{ MHz}$-Takte zwischen einem AXI-Write und dem nächsten AXI-Read; in der Simulation spiegeln die 2 Takte exakt diese synchrone Übernahmezeit wider.

### 2.3 Automatische Assertions (`check_eq` & `check_status`)

Anstatt Wellenformen manuell in GTKWave ablesen zu müssen, zählt die Testbench jeden Prüfpunkt (`chk_cnt`) und jeden Fehler (`err_cnt`):
* `check_eq(label, got, exp)` prüft exakte 32-Bit-Gleichheit inklusive `x`/`z`-Erkennung über den strengen Operator `!==`.
* `check_status(label, exp_q, exp_qn, exp_inv, exp_last_op)` liest `REG_STATUS` über AXI und prüft alle vier kritischen Zustandsparameter in einem Schritt.

Am Ende meldet die Testbench eindeutig `=== TB PASS: 28/28 Checks bestanden (0 Fehler) ===`.

## 3. Überblick über alle 13 Testsequenzen (28 Checks)

| Nr. | Testfall | Geprüftes Verhalten |
| :---: | :--- | :--- |
| **1** | **Hardware-Reset & Version** | `REG_VERSION == 0x15010001`, Startzustand $Q=0, \bar{Q}=1$, `invalid=0`, `last_op=INIT` |
| **2** | **HOLD (`J=0, K=0`)** | Single-Step hält $Q=0, \bar{Q}=1$, erhöht `clk_cnt` auf `1`, lässt `toggle_cnt` auf `0` |
| **3** | **SET (`J=1, K=0`) + Vorschau** | Vor dem Takt: `next_op == SET` und `q_next_preview == 1`; nach dem Step: $Q=1, \bar{Q}=0$ |
| **4** | **HOLD bei $Q=1$** | Single-Step mit `J=0, K=0` hält $Q=1, \bar{Q}=0$ stabil |
| **5** | **RESET (`J=0, K=1`)** | Single-Step setzt $Q=0, \bar{Q}=1$, `last_op=RESET` |
| **6** | **TOGGLE 2× (`J=1, K=1`)** | Zwei aufeinanderfolgende Steps schalten $0 \to 1$ und $1 \to 0$ |
| **7** | **Manual-CLK (`REG_INPUTS[4]`)** | Steigende Flanke `0 -> 1` taktet ($0 \to 1$) und setzt `clk_vis=1`; fallende Flanke `1 -> 0` taktet **nicht** |
| **8** | **Vorrang-`CLEAR`** | `clear=1` erzwingt sofort $Q=0, \bar{Q}=1$; zusätzlicher Single-Step während `clear=1` bleibt wirkungslos |
| **9** | **Vorrang-`PRESET`** | `preset=1` erzwingt sofort $Q=1, \bar{Q}=0$ ohne Takt |
| **10** | **Verbotener Zustand (`INVALID`)** | `preset=1 & clear=1` setzt $Q=1, \bar{Q}=1, \text{invalid}=1$; gleichzeitiges Loslassen stellt $Q \oplus \bar{Q} = 1$ und `invalid=0` wieder her |
| **11** | **Auto-Takt (`SIM_MODE=1`)** | Mit `enable=1`, `speed_sel=3` (Periode 8 Takte) und `J=K=1` werden in 40 Takten mindestens 4 Takt- und Toggle-Ereignisse gezählt |
| **12** | **Zähler-Reset (`clear_cnt`)** | Bit 5 in `REG_CTRL` setzt `clk_cnt` und `toggle_cnt` auf `0`, ohne das FF zu stören |
| **13** | **Vollständiger `soft_reset`** | Bit 4 in `REG_CTRL` setzt FF auf `INIT` ($Q=0, \bar{Q}=1$) sowie `REG_INPUTS` komplett auf `0` zurück |

## 4. Ausführung & Wellenform-Analyse

~~~bash
cd ~/FPGA/myd_c7z020_v2/15_jk_flipflop
./scripts/sim.sh
~~~

Erwartete Ausgabe:

~~~text
VCD info: dumpfile out/jk_flipflop.vcd opened for output.
=== TB PASS: 28/28 Checks bestanden (0 Fehler) ===
tb/tb_jk_flipflop.v:283: $finish called at 2770000 (1ps)
~~~

Bei Bedarf lässt sich der komplette zeitliche Ablauf inklusive interner AXI-Signale und `jk_clk_ce`-Impulse mit `gtkwave out/jk_flipflop.vcd &` inspizieren.