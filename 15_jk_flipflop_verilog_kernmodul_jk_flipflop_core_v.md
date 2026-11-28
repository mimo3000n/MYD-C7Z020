# Verilog-Kernmodul: `rtl/jk_flipflop_core.v` — Detaillierte Analyse

## 1. Aufgabe des Moduls

`jk_flipflop_core.v` bildet das Herzstück des Projekts. Es kapselt die reine digitale Logik eines **flankengetriggerten JK-Flip-Flops** mit vorrangigen Setz-/Rücksetzeingängen (`preset`, `clear`), kombinatorischer Zustandsvorschau für die Wahrheitstabelle sowie Ereignis-Impulsen für nachgelagerte Zähler und die Waveform-Aufzeichnung.

Das Modul kennt weder AXI-Bus-Signale noch Adressdekodierung. Dadurch bleibt es extrem kompakt, leicht mit `yosys` und `netlistsvg` analysierbar und direkt als Baustein für komplexere Schaltungen (z. B. Synchron- oder Asynchronzähler) einsetzbar.

## 2. Schnittstellenbeschreibung

| Port | Richtung | Breite | Bedeutung |
| :--- | :--- | :--- | :--- |
| `clk` | Input | 1 Bit | Systemtakt ($100\text{ MHz}$ aus `FCLK_CLK0`) |
| `rst_n` | Input | 1 Bit | Synchroner Active-Low-Reset (Hardware-Reset oder Soft-Reset) |
| `clk_ce` | Input | 1 Bit | 1-Takt-Clock-Enable für eine steigende JK-Taktflanke |
| `j`, `k` | Input | je 1 Bit | Synchrone JK-Steuereingänge (Active-High) |
| `preset`, `clear` | Input | je 1 Bit | Vorrang-Eingänge (Active-High: `preset` $\to Q=1$, `clear` $\to Q=0$) |
| `q`, `q_n` | Output | je 1 Bit | Ausgänge $Q$ und $\bar{Q}$ (beide `1` im Zustand `INVALID`) |
| `q_prev` | Output | 1 Bit | Wert von $Q$ unmittelbar vor dem letzten Ereignis |
| `invalid` | Output | 1 Bit | Kombinatorisches Flag (`preset & clear`) für den verbotenen Zustand |
| `toggled` | Output | 1 Bit | `1`, wenn das letzte Ereignis den Ausgang $Q$ tatsächlich geändert hat |
| `last_op` | Output | 3 Bit | Code der zuletzt ausgeführten Operation (`0..7`) |
| `next_op` | Output | 3 Bit | Kombinatorische Vorschau der anstehenden Operation |
| `q_next_preview` | Output | 1 Bit | Kombinatorische Vorschau des erwarteten Folgezustands $Q_{n+1}$ |
| `q_changed_pulse` | Output | 1 Bit | 1-Takt-Strobe bei echtem Zustandswechsel an $Q$ ($0 \to 1$ oder $1 \to 0$) |
| `event_pulse` | Output | 1 Bit | 1-Takt-Strobe bei jeder Taktflanke oder `PRESET`/`CLEAR`-Änderung |

## 3. Wieso und Warum — Zentrale Design-Entscheidungen

### 3.1 Single-Clock-Design mit `clk_ce` statt Gated Clock

In der klassischen TTL-Welt (z. B. 74LS76) legt man ein langsames $1\text{ Hz}$-Taktsignal direkt auf den Clock-Pin des Flip-Flops. Auf einem FPGA ist genau dieses Vorgehen ein bekanntes Anti-Pattern: Ein im Logik-Fabric erzeugtes Taktsignal läuft nicht über das dedizierte globale Taktnetzwerk (`BUFG`), erzeugt unkontrollierbaren Clock-Skew und erschwert die statische Timing-Analyse (STA).

Deshalb arbeitet `jk_flipflop_core` permanent mit dem globalen $100\text{ MHz}$-Takt `clk`. Eine wirksame steigende JK-Taktflanke wird als genau **einen Taktzyklus ($10\text{ ns}$) breiter Enable-Impuls `clk_ce`** übergeben. Der Vorteil:
* Nur eine einzige Clock-Domain im gesamten FPGA (`clk_fpga_0`).
* Sämtliche Register lassen sich fehlerfrei durch Vivado analysieren (`WNS = +3,801 ns`, `0` Hold-Verletzungen).
* Auto-Takt, Single-Step und `manual_clk` lassen sich im Wrapper sauber auf ein einziges `clk_ce`-Signal zusammenführen.

### 3.2 Explizite charakteristische Gleichung

Die Zustandsübergangsfunktion wird als eigene kombinatorische Leitung formuliert:

~~~verilog
wire jk_next_q = (j & ~q_reg) | (~k & q_reg);
~~~

Mathematisch entspricht das direkt der charakteristischen Gleichung des JK-Flip-Flops:

$$Q_{n+1} = (J \cdot \bar{Q}_n) + (\bar{K} \cdot Q_n)$$

Daraus ergeben sich ohne zusätzliche Fallunterscheidung alle vier synchronen Modi:

| $J$ | $K$ | Berechnung | Ergebnis $Q_{n+1}$ | Operation (`OP`) |
| :---: | :---: | :--- | :---: | :--- |
| `0` | `0` | $(0 \cdot \bar{Q}) + (1 \cdot Q)$ | $Q_n$ | `HOLD` (`3'd0`) |
| `0` | `1` | $(0 \cdot \bar{Q}) + (0 \cdot Q)$ | `0` | `RESET` (`3'd1`) |
| `1` | `0` | $(1 \cdot \bar{Q}) + (1 \cdot Q)$ | `1` | `SET` (`3'd2`) |
| `1` | `1` | $(1 \cdot \bar{Q}) + (0 \cdot Q)$ | $\bar{Q}_n$ | `TOGGLE` (`3'd3`) |

**Warum diese Schreibweise statt eines `case`-Blocks für `jk_next_q`?**
Sie bildet 1:1 die Lehrbuch-Formel ab und sorgt dafür, dass Yosys/`netlistsvg` in `docs/schematics/jk_flipflop_core_rtl.svg` die beiden Rückkopplungszweige ($\bar{Q}$ zu $J$ und $Q$ zu $\bar{K}$) unmittelbar erkennbar synthetisiert.

### 3.3 Getrennte Ausgangsregister `q_reg` und `qn_reg` für `INVALID`

In vielen einfachen FPGA-Beispielen wird der komplementäre Ausgang lediglich über `assign q_n = ~q_reg;` erzeugt. Damit wäre der reale, lehrreiche Sonderfall eines NAND-basierten JK-Flip-Flops — nämlich `PRESET = 1` und `CLEAR = 1` gleichzeitig — gar nicht abbildbar, weil $Q$ und $\bar{Q}$ dann niemals gleichzeitig `1` sein könnten.

Aus diesem Grund besitzt `jk_flipflop_core` zwei eigene Register (`q_reg` und `qn_reg`):
1. **Im Normalbetrieb** werden beide bei jeder `clk_ce`-Flanke exakt komplementär beschrieben (`q_reg <= jk_next_q; qn_reg <= ~jk_next_q;`).
2. **Bei `preset && clear`** werden beide Ausgänge aktiv auf `1` gezwungen (`q_reg <= 1'b1; qn_reg <= 1'b1;`), `invalid` geht auf `1`, und `last_op` meldet `OP_INVALID` (`3'd6`).
3. **Deterministische Auflösung beim Verlassen von `INVALID`:** In einer realen diskreten Schaltung führt das gleichzeitige Loslassen von `PRESET` und `CLEAR` in eine Race Condition (Metastabilität / zufälliger Endzustand). Im FPGA lösen wir diesen Übergang bewusst deterministisch auf:

~~~verilog
end else if (q_reg == qn_reg) begin
    qn_reg          <= ~q_reg;
    event_pulse_reg <= 1'b1;
end
~~~

Sobald beide Vorrangeingänge wieder `0` sind, stellt der Kern im nächsten $10\text{ ns}$-Takt sofort einen gültigen komplementären Zustand ($\bar{Q} = \neg Q$) her und meldet das Ereignis an die Waveform.

### 3.4 Sofortiger `PRESET`/`CLEAR`-Vorrang ohne echte asynchrone Resets

Echte asynchrone `PRESET`- und `CLEAR`-Pfade an FPGA-Flip-Flops über benutzergesteuerte Register-Bits können zu Recovery-/Removal-Verletzungen und Glitches führen. Stattdessen wertet der Kern `preset` und `clear` im synchronen `always @(posedge clk)`-Block **vor** `clk_ce` aus:
* Für den menschlichen Beobachter und die AXI-Software wirken `PRESET` und `CLEAR` sofort (Reaktionszeit maximal $10\text{ ns}$, völlig unabhängig von `clk_ce`).
* Ein während aktivem `PRESET` oder `CLEAR` ausgelöster `clk_ce`-Impuls wird ignoriert — genau wie in der realen Wahrheitstabelle (`CLK = x`).
* Über `prev_preset` und `prev_clear` (`async_ctrl_changed`) wird sichergestellt, dass `event_pulse` nur bei einer **Änderung** der Vorrangeingänge einmalig feuert und nicht dauerhaft bei jedem $100\text{ MHz}$-Takt den Ereigniszähler überlaufen lässt.

### 3.5 Kombinatorische Vorschau (`next_op`, `q_next_preview`)

Der kombinatorische Block `always @(*)` berechnet permanent, was die aktuell anliegenden Eingänge bewirken werden:
* Sind `preset` und/oder `clear` aktiv, dominiert deren Priorität sofort (`OP_INVALID`, `OP_PRESET`, `OP_CLEAR`).
* Andernfalls bestimmt `{j, k}` die nächste synchrone Operation (`HOLD`, `RESET`, `SET`, `TOGGLE`) und `q_next_preview = jk_next_q` zeigt exakt den Wert an, den $Q$ nach der nächsten Taktflanke annehmen wird.

**Warum in Hardware statt im JavaScript des Browsers?**
Weil die Wahrheitstabelle im Dashboard so garantiert die echte FPGA-Logik widerspiegelt (`Single Source of Truth`) — weicht die Hardware jemals von der Erwartung ab, sieht man es sofort.

### 3.6 Ereignis- und Toggle-Impulse (`event_pulse`, `q_changed_pulse`)

Beide Ausgänge sind als 1-Takt-Strobes ausgelegt (`<= 1'b0` als Default am Anfang jedes Takts):
* `q_changed_pulse` feuert nur, wenn sich $Q$ wirklich geändert hat (`jk_next_q != q_reg` bzw. Wechsel durch `PRESET`/`CLEAR`). Damit zählt `toggle_cnt` im Wrapper echte Ausgangswechsel statt bloßer Taktflanken (bei `HOLD` bleibt `toggle_cnt` konstant).
* `event_pulse` feuert bei jeder wirksamen Taktflanke **und** bei jedem Aktivieren/Loslassen von `PRESET`/`CLEAR`. Der Wrapper inkrementiert damit `event_seq`, woran das Web-Dashboard zuverlässig neue Waveform-Ereignisse erkennt.

## 4. Operations-Kodierung (`last_op` / `next_op`)

| Code (3 Bit) | Konstante | Bedeutung |
| :---: | :--- | :--- |
| `3'd0` | `OP_HOLD` | $J=0, K=0$: Zustand halten ($Q_{n+1} = Q_n$) |
| `3'd1` | `OP_RESET` | $J=0, K=1$: Synchrones Rücksetzen ($Q_{n+1} = 0$) |
| `3'd2` | `OP_SET` | $J=1, K=0$: Synchrones Setzen ($Q_{n+1} = 1$) |
| `3'd3` | `OP_TOGGLE` | $J=1, K=1$: Invertieren ($Q_{n+1} = \bar{Q}_n$) |
| `3'd4` | `OP_PRESET` | Vorrang-Setzen (`preset=1, clear=0`) |
| `3'd5` | `OP_CLEAR` | Vorrang-Rücksetzen (`preset=0, clear=1`) |
| `3'd6` | `OP_INVALID` | Verbotener Zustand (`preset=1, clear=1`, $Q=\bar{Q}=1$) |
| `3'd7` | `OP_INIT` | Ausgangszustand unmittelbar nach Hardware- oder Soft-Reset |