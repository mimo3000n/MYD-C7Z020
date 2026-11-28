# AXI4-Lite-Wrapper: `rtl/axi_jk_flipflop.v` — Detaillierte Analyse

## 1. Aufgabe des Moduls

`axi_jk_flipflop.v` integriert `jk_flipflop_core` als standardkonformes **32-Bit-AXI4-Lite-Slave-Peripheral** in das Zynq-7020-System (`M_AXI_GP0`, Basisadresse `0x43C00000`, Adressbreite `C_S_AXI_ADDR_WIDTH = 5`). Neben dem AXI-Protokoll-Handshake übernimmt das Modul vier zentrale Systemaufgaben:
1. Speicherabbildung aller Steuer-, Eingangs-, Status- und Zählregister.
2. Erzeugung von 1-Takt-Auto-Clear-Impulsen (W1P) für `step`, `soft_reset` und `clear_cnt`.
3. Generierung des 1-Takt-Clock-Enables `jk_clk_ce` aus drei umschaltbaren Taktquellen (Auto-Taktteiler, Single-Step, Manual-CLK).
4. Zählung von Taktflanken (`clk_cnt`), echten $Q$-Zustandswechseln (`toggle_cnt`) und Ereignissequenzen (`event_seq`).

## 2. Vollständige Register-Map (`0x43C00000`)

Die Wort-Adressierung nutzt `axi_awaddr[4:2]` bzw. `axi_araddr[4:2]` (8 × 32-Bit-Register auf 4-Byte-Grenzen):

| Offset | Physik. Adresse | Name | Zugriff | Bitbelegung & Funktion |
| :--- | :--- | :--- | :---: | :--- |
| `0x00` | `0x43C00000` | `REG_CTRL` | R/W | `[0]` `enable` (`1`=Auto-Takt, `0`=Hold/Step)<br>`[2:1]` `speed_sel` (`0`=$0{,}5\text{ Hz}$, `1`=$1\text{ Hz}$, `2`=$2\text{ Hz}$, `3`=$5\text{ Hz}$)<br>`[3]` `step` (W1P: +1 Flanke im Hold-Modus)<br>`[4]` `soft_reset` (W1P: FF, Eingänge & Zähler zurücksetzen)<br>`[5]` `clear_cnt` (W1P: nur Zähler nullen) |
| `0x04` | `0x43C00004` | `REG_INPUTS` | R/W | `[0]` `j`<br>`[1]` `k`<br>`[2]` `preset`<br>`[3]` `clear`<br>`[4]` `manual_clk` (direkter Taktpegel im Hold-Modus) |
| `0x08` | `0x43C00008` | `REG_STATUS` | R | `[0]` `q`, `[1]` `q_n`, `[2]` `q_prev`, `[3]` `clk_vis`<br>`[4]` `invalid`, `[5]` `toggled`<br>`[8:6]` `last_op`, `[11:9]` `next_op`, `[12]` `q_next_preview`<br>`[31:16]` `event_seq` (16-Bit Ereigniszähler) |
| `0x0C` | `0x43C0000C` | `REG_CLK_CNT` | R | `[31:0]` Summe aller ausgeführten CLK-Flanken |
| `0x10` | `0x43C00010` | `REG_TOGGLE_CNT` | R | `[31:0]` Summe aller echten Zustandswechsel an $Q$ |
| `0x14` | `0x43C00014` | `REG_DIV_INFO` | R | `[27:0]` aktueller Stand des 28-Bit-Taktteilers `div_cnt` |
| `0x18` | `0x43C00018` | `REG_VERSION` | R | Fixwert `0x15010001` |

## 3. Wieso und Warum — Zentrale Design-Entscheidungen

### 3.1 Write-1-Pulse (W1P) mit automatischem Clear nach 1 Takt

Steueraktionen wie `+1 CLK Step`, `Soft-Reset` und `Zähler Nullen` sind Einzelereignisse, keine Dauerpegel. Würde Software erst eine `1` und danach wieder eine `0` in das Register schreiben müssen, entstünden zwei Probleme:
* Höhere Bus-Latenz und Risiko, dass bei einem Abbruch zwischen beiden Writes ein dauerhafter Reset oder Dauer-Step hängen bleibt.
* Unnötig komplizierte Read-Modify-Write-Logik im Webserver.

Deshalb werden `step_pulse`, `soft_reset_pulse` und `clear_cnt_pulse` zu Beginn jedes Taktzyklus standardmäßig auf `1'b0` gesetzt und nur im Takt eines gültigen AXI-Writes (`slv_reg_wren && S_AXI_WSTRB[0]`) für genau $10\text{ ns}$ auf `1'b1` gezogen. Beim Zurücklesen von `REG_CTRL` liefern diese Bits immer `0`.

### 3.2 Zusammenführung der drei Taktquellen auf `jk_clk_ce`

~~~verilog
wire auto_clk_vis    = reg_enable && (div_cnt >= div_half);
wire manual_clk_rise = (~reg_enable) && reg_manual_clk && (~manual_clk_d);
wire jk_clk_ce       = reg_enable ? auto_ce : (step_pulse | manual_clk_rise);
wire clk_vis         = reg_enable ? auto_clk_vis : reg_manual_clk;
~~~

**Warum genau diese Logik?**
* **Auto-Takt (`reg_enable == 1`):** Der 28-Bit-Zähler `div_cnt` läuft von `0` bis `div_period - 1`. In der ersten Periodenhälfte (`div_cnt < div_half`) ist `auto_clk_vis = 0`, in der zweiten Hälfte `1` (exaktes $50\,\%$-Tastverhältnis). Genau beim Übergang `div_cnt == div_half - 1` feuert `auto_ce` für einen Takt — also präzise auf der **steigenden Flanke** des sichtbaren Rechtecktakts.
* **Single-Step (`reg_enable == 0`, `step_pulse == 1`):** Erzeugt genau einen Enable-Impuls. Um Fehlbedienungen auszuschließen, ist `step_pulse` mit `~S_AXI_WDATA[0]` verknüpft, sodass ein Step im laufenden Auto-Betrieb ignoriert wird.
* **Manual-CLK (`reg_enable == 0`, `reg_manual_clk`):** Durch Speicherung des vorherigen Werts in `manual_clk_d` entsteht ein klassischer digitaler Flankendetektor (`reg_manual_clk & ~manual_clk_d`). Dadurch taktet das JK-Flip-Flop ausschließlich beim Wechsel `0 -> 1`, während `1 -> 0` den Zustand unberührt lässt — identisch zu einem physischen Taster/Schalter an einem flankengetriggerten Baustein.

### 3.3 Frequenzwechsel ohne Zähler-Überlauf (`speed_changed_pulse`)

Schaltet der Benutzer im laufenden Auto-Betrieb von $0{,}5\text{ Hz}$ (`div_period = 200_000_000`) auf $5\text{ Hz}$ (`div_period = 20_000_000`) um, könnte `div_cnt` bereits bei z. B. `150_000_000` stehen. Ohne Reset des Teilers würde der Vergleich `div_cnt == div_half - 1` verpasst. Durch `speed_changed_pulse` wird `div_cnt` beim Wechsel von `reg_speed_sel` sofort sauber auf `0` zurückgesetzt, sodass die neue Frequenz ohne Verzögerung exakt anläuft.

### 3.4 Der Parameter `SIM_MODE` für schnelle Simulation

Bei $100\text{ MHz}$ Systemtakt dauert eine einzige $0{,}5\text{ Hz}$-Periode $200\,000\,000$ Taktzyklen. Eine RTL-Simulation mit Icarus Verilog würde dafür viele Minuten Rechenzeit benötigen.

| `reg_speed_sel` | Synthese (`SIM_MODE = 0`) | Simulation (`SIM_MODE = 1`) |
| :---: | :--- | :--- |
| `2'd0` | $200\,000\,000$ Takte ($0{,}5\text{ Hz}$) | $64$ Takte |
| `2'd1` | $100\,000\,000$ Takte ($1{,}0\text{ Hz}$, Default) | $32$ Takte |
| `2'd2` | $50\,000\,000$ Takte ($2{,}0\text{ Hz}$) | $16$ Takte |
| `2'd3` | $20\,000\,000$ Takte ($5{,}0\text{ Hz}$) | $8$ Takte |

Vivado synthetisiert mit dem Default `SIM_MODE = 0` die exakten Echtzeit-Frequenzen, während `tb_jk_flipflop.v` das Modul mit `.SIM_MODE(1)` instanziiert und so den kompletten Auto-Taktpfad in wenigen Mikrosekunden Simulationszeit verifiziert.

### 3.5 Vollständiger Soft-Reset vs. reines Zähler-Nullen

In `REG_CTRL` sind bewusst zwei getrennte Rücksetz-Bits vorgesehen:
* **`soft_reset` (`Bit 4`):** Zieht `core_rst_n` für einen Takt auf `0` und löscht gleichzeitig `reg_enable`, alle Eingänge (`j`, `k`, `preset`, `clear`, `manual_clk`), `div_cnt` sowie alle Statistikzähler. Das System landet in einem exakt reproduzierbaren Startzustand (`INIT`, $Q=0, \bar{Q}=1$).
* **`clear_cnt` (`Bit 5`):** Löscht ausschließlich `clk_cnt`, `toggle_cnt` und `event_seq`, ohne das laufende Flip-Flop oder die gesetzten Eingänge zu stören — ideal für gezielte Messserien.

### 3.6 Regelkonformer AXI4-Lite-Handshake

Die Write- und Read-Kanäle implementieren das bewährte Xilinx-AXI4-Lite-Muster (`aw_en` verhindert doppeltes Akzeptieren vor abgeschlossener `BVALID`/`BREADY`-Quittung; `slv_reg_rden` verhindert Überschreiben von `axi_rdata` solange `axi_rvalid` noch anliegt). Alle Antworten liefern `OKAY` (`2'b00`), und Schreibzugriffe auf Read-Only-Register (`0x08..0x18`) werden sauber quittiert, ohne interne Register zu verändern.