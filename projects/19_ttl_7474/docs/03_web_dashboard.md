# 19_ttl_7474 — Web-Dashboard & REST-API

*English version: [en/03_web_dashboard.md](en/03_web_dashboard.md)*

## Architektur

- **Backend `sw/ttl_7474_web.py`:** Registerzugriff über `common/py/fpga_common.DevMemRegFile` (`0x43C00000`, immer 32 Bit), HTTP über `common/py/web_base.py`. Ein `EventPoller` leert alle 25 ms das Hardware-Event-Log; nach `soft_reset` startet seine Zeitbasis neu (`reset_time()`), weil der Zeitzähler des Logs am Soft-Reset hängt.
- **Mock `sw/ttl7474_sim.py`:** kein grobes Nachahmen wie in 18, sondern ein **taktgenaues Python-Modell** derselben Registerkarte (Gatter, Verhaltensmodell, Synchronisierer, xorshift64 mit gleichem Startwert, Stimulus, `evt_detect`, `evt_log`). Jeder Registerzugriff lässt 300 Takte vergehen. `test_sw.sh` lässt das unveränderte `hw_smoke.py` gegen dieses Modell laufen; Setup/Hold-Tabelle und Metastabilitäts-Statistik stimmen mit dem Board überein (bei p = 1/16: τ = 8,08 im Modell, 8,09 am Board, beide 2 ungelöste Fälle).
- **Frontend `sw/web_ui/index.html`:** eine Seite, Polling alle 400 ms.

## Aufbau der Seite

| Bereich | Inhalt |
| :--- | :--- |
| oben links | 6-NAND-Schaltbild für FF1 oder FF2: Eingänge mit Pegel, an jedem Gattereingang Netzname und Wert (`G4=0`), Ausgänge Q/Q̄. **Orange umrandet sind die Gatter, die im nächsten Schritt schalten** (berechnet aus denselben Gleichungen wie `ttl7474_nand.v`). Darunter Q des Verhaltensmodells und der Zustand ruhig / unruhig / schwingt. „Gatter eingefroren“ plus „1 Schritt“ / „3 Schritte“ zeigt die Ausbreitung Schritt für Schritt |
| oben rechts | 8 Pin-Schalter, CP1-Puls, „Rennen: D1 + CP1 zugleich“, „PRE + CLR los“, Kette, Jitter mit p, Laufzeit (1 … 15 Schritte) und „Trägheit“ (beide lösen soft_reset aus, die Laufzeit stellt den Sweep auf −4n … +3n), Policy, Setup/Hold-Fenster, soft_reset. Darunter ab HW `0x1903` „je Gatter“ mit ↑/↓ für G1 … G6 (je 1 … 4 Schritte; jede Änderung schaltet die Laufzeit je Gatter ein und löst soft_reset aus, Sweep −16 … +12). Ist „je Gatter“ aus, sind die Auswahlen abgeblendet: Sie zeigen die gespeicherten Werte, die erst beim Einschalten wirken. „alle 1/1“ setzt alle Gatter zurück, ohne „je Gatter“ umzuschalten. Funktionstabelle des 74x74 mit markierter aktiver Zeile, 8 Kennzahlen |
| unten links | Stimulus-Sweep: je Offset neu / alt / schwingt (bei ×8/×32 Anteil „neu“ in %), zweite Zeile Verhaltensmodell. Metastabilität: 200/1000/3000 Rennen, Histogramm der unruhigen Schritte mit logarithmischer Achse und gestrichelter τ-Fit-Geraden (Fit ab k = 5n, ab Laufzeit 2 auch τ in Laufzeiten). Die Messung läuft in der Mitte des Rennfensters aus dem letzten Sweep D → 1; ohne schwingenden Offset beim Standard-Offset. Ab HW `0x1904` steht darunter das Unruhe-Profil: mittlere Wechsel je Gatter, wann Eingangs- und Ausgangslatch ruhig werden, und P(Q = 1), wenn G2 während der Unruhe meist 0 war |
| unten rechts | Event-Log: Q1/Q2 je Gatter und Verhalten, Flags B (unruhig), O (schwingt), M (Abweichung), S (Setup/Hold), Statuswort. Ab SW 0.4.2 pausiert das Log während Metastabilitäts-Läufen und Sweeps: Ein Lauf erzeugt rund 16 Events je Rennen, das FIFO mit 64 Einträgen lief dabei sofort über. Danach steht dort eine Zeile wie „Meta 1000 Rennen: 15751 Events nicht protokolliert“; ein einzelner Stimulus wird weiter protokolliert |

## Screenshots (live, HW `0x19040000`, SW `v0.4.2`)

### 01 — Ruhezustand

![Ruhezustand](images/01_19_ttl_7474.png)

Nach soft_reset: G1…G6 = 0 1 1 1 0 1, Q = 0 in beiden Modellen, kein Gatter aktiv.

### 02 — D1, dann CP1

![Flanke mit D=1](images/02_19_ttl_7474.png)

D1 und CP1 in zwei Zugriffen: G2 ist gefallen und hält G5 = Q auf 1. Unruhe letzte = 3 Schritte.

### 03 — Einzelschritt nach der Flanke

![Einzelschritt](images/03_19_ttl_7474.png)

Gatter eingefroren, D1 = 1, CP1 = 1, ein Schritt: G2 ist schon 0, Q noch 0. Orange: G5 schaltet im nächsten Schritt.

### 04 — Rennen

![Rennen](images/04_19_ttl_7474.png)

D1 und CP1 in einem Schreibzugriff: Der Ausgangs-Latch schwingt, `osc_flag` = 1. Die Funktionstabelle zeigt trotzdem „Flanke übernimmt D = 1“; die Tabelle kennt keine Zeit.

### 05 — Stimulus-Sweep

![Sweep](images/05_19_ttl_7474.png)

D → 1, offset −4…+3: `NNNNXAAA`. Setup 1 Schritt, Hold 0, bei offset 0 schwingt das Gatter. Das Verhaltensmodell (Fenster 0/0) übernimmt bei offset 0 schon den neuen Wert.

### 06 — Metastabilität

![Metastabilität](images/06_19_ttl_7474.png)

Jitter p = 1/4, 1000 Rennen: P(Q = 1) ≈ 0,67, τ ≈ 2 Schritte. Die Balken ab k = 5 liegen auf der logarithmischen Achse auf einer Geraden: exponentielles Ausklingen.

### 07 — Kette FF1 → FF2

![Kette](images/07_19_ttl_7474.png)

Zwei CP1-Pulse mit D1 = 1: Q1 = Q2 = 1, Ansicht FF2 mit D = Q1 am Eingang.

### 08 — Laufzeit 4 mit Trägheit

![Laufzeit 4, Trägheit](images/08_19_ttl_7474.png)

Laufzeit 4 Schritte, Trägheit an. Sweep D → 1 von −16 bis +12: `N×16 X A×12`, nur Offset 0 schwingt (mit Transport wären es −3 … +3). Darunter 1000 Rennen mit Jitter p = 1/4: Das Histogramm ist zweigipflig, ein Teil der Rennen löst sich nach wenigen Schritten, der Rest ab etwa 20 Schritten; τ liegt bei rund einer Laufzeit.

### 09 — G4 steigend 1, fallend 4: das Rennfenster wandert

![G4 1/4](images/09_19_ttl_7474.png)

Laufzeit je Gatter, nur G4 fällt in 4 Schritten statt in 1. Sweep D → 1 von −8 bis +8: `N×5 X A×11`, das Rennfenster liegt jetzt bei −3 statt bei 0 – die Setup-Zeit ist um 3 Schritte gewachsen. Die Messung darunter läuft automatisch bei Offset −3; P(Q = 1) liegt bei rund 0,33 statt 0,68.

### 10 — Unruhe-Profil mit langsamem Ausgangslatch

![Unruhe-Profil, G5 3/3](images/10_19_ttl_7474.png)

Laufzeit je Gatter, G5 steigt und fällt in 3 Schritten. 1000 Rennen mit p = 1/4 bei Offset 0. Die Profilzeile unter dem Ergebnis zeigt, dass G3/G4 am häufigsten wechseln und der Eingangslatch wie bei 1/1 nach gut 5 Takten ruhig ist; nur der Ausgang wird rund 4,5 Takte später ruhig. P(Q = 1) bleibt bei etwa 0,67.

## REST-Endpunkte (`http://192.168.50.2:8080`)

| Methode | Pfad | Inhalt |
| :---: | :--- | :--- |
| GET | `/api/status` | Version, CTRL-Felder, `pins`, Fenster, `status` (dekodiert), `g1`/`g2`, `stable1/2`, `eff`, Zähler, `settle_last/max`, `gate_dly`, `gate_inert`, `gate_n` (Zeitbasis: Laufzeit, mit „je Gatter“ 4), ab `0x1903` `gate_gd_en` und `gate_gd` (6 Paare [↑, ↓]) |
| GET | `/api/events?since_id=N&limit=M` | Ereignisse mit `t_us`, `dt_us`, dekodiertem Statuswort, `overflow`, `dropped`; ab SW 0.4.2 nach `/api/meta` und `/api/sweep` eine Zeile mit `note` und `suppressed` statt der Events des Laufs |
| POST | `/api/ctrl` | `viol_policy`, `chain`, `jit_en`, `jit_p`, `gate_run`, `gate_dly` (0–15), `gate_inert`, ab `0x1903` `gate_gd_en` und `gate_gd` (6 Paare [↑, ↓], je 1–4; sonst 400); `soft_reset`, `clear_cnt`, `step_clk`, `gate_steps` (1–64), `clear_events` |
| POST | `/api/pins` | `d1` … `clr2_n`, `setup_win`, `hold_win`. Mehrere Pins einzeln in der Reihenfolge PRE/CLR → D → CP; `together: 1` schreibt sie in einem Zugriff |
| POST | `/api/stim` | `offset`, `d`, `prep` (Standard 1: vorher Q1 = 1 − d) → `gate` (`new`/`old`/`osc`), `beh`, `setup`, `hold`, `settle`, ab `0x1904` `prof` (`tg` je Gatter, `t_in`/`t_out` in Takten nach der CP-Flanke, `g2lo`; `profile: 0` lässt es aus, Sweeps lesen es nicht) |
| POST | `/api/sweep` | `from`, `to` (−64…64), `d`, `repeat` (1–64, höchstens 4096 Läufe) → je Offset `new`, `old`, `osc`, `beh_new`, `setup_n`, `hold_n`, `settle_mean/max` |
| POST | `/api/meta` | `runs` (10–5000), `d`, `offset` → `p_q1`, `unresolved`, `hist`, `gate_n`, `gate_inert`, `window_steps`, `fit` (`tau_steps`, `tau_ns`, `tau_gates` = τ / n, mit „je Gatter“ `null`), `gate_gd_en`, `gate_gd`. Fit ab k = 5n bzw. 5 × mittlere Laufzeit je Gatter. Ab `0x1904` `profile` über alle aufgelösten Rennen: `tg_mean`, `t_in_mean`, `dt_out_mean/min/max`, `g2lo_hi`/`g2lo_lo` (`n`, `p_q1`). Der Stimulus setzt Q1 vorher bei Offset −4n |
