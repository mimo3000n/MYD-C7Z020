# 17_sr_latch — Web-Dashboard & Backend-Architektur

## Systemarchitektur (`sw/sr_latch_web.py` & `sw/web_ui/`)

Das Analyse-Dashboard läuft direkt auf dem ARM-Core (PetaLinux 2026.2) des **MYD-C7Z020-V2 (`192.168.50.2:8080`)** und bildet eine leichtgewichtige Brücke zwischen dem AXI4-Lite-Hardware-Registerraum und dem Browser:

- **Backend (`sw/sr_latch_web.py` + `common/py`):** Nutzt `ReusableThreadingHTTPServer`, `make_handler`, `load_version_info` und `build_status_payload` aus `common/py/web_base.py` sowie `EventPoller` (`note_now`, `unwrap_us`, `start`, `stop`) aus `common/py/fpga_common.py` auf `0.0.0.0:8080`. Die Hardware-Klasse `SrLatchHw` öffnet `/dev/mem` (`os.O_RDWR | os.O_SYNC`), mappt `0x43C00000` (`AXI_SIZE = 0x10000`) per `mmap.mmap` und synchronisiert parallele HTTP-Requests über ein `threading.Lock`.
- **Mock-Modus (`--mock`):** Bildet alle drei Modi, Race-Policies und den 8-Schritt-Prellburst in Software nach, um UI-Änderungen lokal ohne Board zu testen.
- **Caching & Auslieferung:** Alle Antworten (JSON und statische Assets) senden `Cache-Control: no-store`. Beim Ausliefern von `index.html` ersetzt das Backend `__ASSET_VER__` dynamisch durch `<sw_version>-<mtime>` als automatischen Cache-Buster.

## REST-API-Spezifikation

| Endpunkt | Methode | Request-Payload / Funktion | Antwort |
| :--- | :---: | :--- | :--- |
| `/` und `/<asset>` | `GET` | Liefert `index.html`, `style.css` und `app.js` (mit Path-Traversal-Schutz auf `ui_dir`) | Dateiinhalt (`text/html`, `text/css`, `application/javascript`) |
| `/api/status` | `GET` | Liest `REG_CTRL`, `REG_INPUTS`, `REG_STATUS`, alle 3 Zähler und `REG_VERSION` | Dekodiertes JSON-Statusobjekt |
| `/api/ctrl` | `POST` | JSON mit optionalen Feldern: `mode`, `race_policy`, `soft_reset`, `clear_cnt`, `sim_release`, `bounce_trig` | Aktuelles Status-JSON nach Schreibzugriff |
| `/api/inputs` | `POST` | JSON mit optionalen Feldern: `s`, `r`, `en`, `bounce_target` | Aktuelles Status-JSON nach Schreibzugriff |

### Beispielantwort `GET /api/status`

~~~json
{
  "version": "0x17020001",
  "hw_version_expected": "0x17020001",
  "sw_version": "1.1.6",
  "build_ts_raw": "0x0E34C826",
  "build_ts": "2026-12-01 12:32:38",
  "mode": 0,
  "mode_name": "NOR",
  "race_policy": 0,
  "race_policy_name": "Q0",
  "s": 0,
  "r": 0,
  "en": 1,
  "bounce_target": 0,
  "bounce_active": 0,
  "s_eff": 0,
  "r_eff": 0,
  "en_eff": 1,
  "q": 0,
  "q_n": 1,
  "q_prev": 0,
  "invalid": 0,
  "race_flag": 0,
  "changed": 0,
  "last_op": 0,
  "last_op_name": "INIT",
  "event_seq": 45,
  "change_cnt": 16,
  "invalid_cnt": 0,
  "race_cnt": 0,
  "evt_overflow": 0,
  "evt_dropped": 0
}
~~~

## Responsive `100dvh` 2×2-Oberfläche (`sw/web_ui/`)

Die Oberfläche ist als scrollfreies `100dvh`-Grid mit einer `42px`-Kopfzeile (`17_sr_latch`, `AXI 0x43C00000`, `HW`-, `SW`- und `Build`-Timestamp-Badges (inkl. gelber Mismatch-Warnung bei abweichendem Bitstream), `Seq #` und `last_op`-Pill) und vier gleichgewichteten Analyse-Karten aufgebaut. Unterhalb von `900px` Viewport-Breite stapelt das Grid automatisch einspaltig. Das Frontend pollt `/api/status` alle `120 ms`.

| Quadrant | Komponente | Funktionsdetails |
| :--- | :--- | :--- |
| **Oben links** | **Schaltbild (Live-Pfad)** | Dynamisches SVG (`viewBox="0 0 336 178"`) für `NOR`, `NAND` und `Gated SR` (`G-NAND` + gestrichelte `EN`-Leitung). Rückkopplungen verlaufen rein **orthogonal im 90°-Winkel** (`y=84` und `y=90`) außerhalb der Gatterblöcke; `Q=1`/`/Q=1` leuchten grün (`#22c55e`), `invalid == 1` färbt beide Rückkopplungspfade rot (`#ef4444`). |
| **Oben rechts** | **Steuerung & Status** | Moduswahl (`NOR`, `NAND`, `Gated SR`), Race-Policy (`Q=0`, `Q=1`, `LFSR`), Eingangs-Toggles (`S`, `R`, `EN`), Experiment-Aktionen (`Race (11→00)` / `Race (00→11)` / `Race (EN 1→0)`, `Prell-Demo S`/`/S`, `Prell-Demo R`/`/R`), `Zähler 0`, `Soft-Reset`, 5 Status-LEDs (`Q`, `/Q`, `INVALID`, `RACE`, `EN_EFF`), Prell-Badge und 3 Live-Zähler (`Wechsel`, `Invalid`, `Race`). |
| **Unten links** | **Klickbare Wahrheitstabelle** | Passt Spalten (`S`/`R`, `/S`/`/R` oder `EN`/`S`/`R`) und aktive Zeilenmarkierung automatisch an den Modus an. Ein Klick auf eine Zeile sendet direkt `POST /api/inputs`. |
| **Unten rechts** | **Digital-Waveform** | HiDPI-`<canvas>` (`devicePixelRatio`) mit `ResizeObserver`, `140` Ringpuffer-Samples über 7 Spuren (`EN`, `S`, `R`, `Q`, `/Q`, `INV`, `RACE`) und `Hold Freeze`-Umschalter zum Einfrieren für Detailanalysen. |

## Interaktion: Race-Experiment aus dem Browser

Da sich im Browser mehrere Eingänge manuell nicht garantiert im selben 10-ns-FPGA-Takt umschalten lassen, führt der Race-Button je nach Modus eine atomar getaktete Sequenz aus:

- **NOR (`Race (11→00)`) & NAND (`Race (00→11)`):**
  1. `POST /api/inputs` versetzt das Latch in den verbotenen Zustand (`s=0, r=0` bei NAND, sonst `s=1, r=1`).
  2. `POST /api/ctrl` mit `{"sim_release": 1}` setzt in `axi_sr_latch.v` beide Eingänge innerhalb eines einzigen 100-MHz-Taktes auf den Haltepegel zurück und triggert die Hardware-Race-Detektion.
- **Gated SR (`Race (EN 1→0)`):**
  1. `POST /api/inputs` mit `{"s": 1, "r": 1, "en": 1}` aktiviert beide Gated-NAND-Zweige gleichzeitig (`INVALID`).
  2. `POST /api/inputs` mit `{"en": 0}` sperrt beide Eingänge gleichzeitig über das `EN`-Gate und löst `RACE` aus.
  3. `POST /api/inputs` mit `{"s": 0, "r": 0}` setzt die Dateneingänge bei gesperrtem Gate (`EN=0`) zurück, sodass `Q`, `/Q` und `RACE=1` erhalten bleiben, ein späteres Einschalten von `EN: 1` aber sauber in `HOLD` statt erneut in `INVALID` wechselt.


### Endpunkt `GET /api/events`

Liefert entkoppelte Ereignisse aus dem Ringpuffer (`since`, `limit`) mit entpacktem, überlaufkorrigiertem 32-Bit-Hardware-Zeitstempel seit Bitstream-Load (`t_us`, in der Tabelle als `t (ms)` dargestellt), Delta zum vorherigen Ereignis (`dt_us`, nach „Log leeren“ über `EventPoller.reset_delta()` wieder bei `0`), `op`, `mode`, Pin-Zustand und `q` sowie `overflow`/`dropped`-Zählern (SW `v1.1.0`, `dt_us`-Reset ab `v1.1.6`).

## Live-Screenshots (`docs/images/`)

- **NOR-Modus & Live-Schaltbild:** ![NOR-Modus](images/01_nor_overview.png)
- **Gated-SR-Modus (`EN 1→0` Race):** ![Gated-SR-Race](images/02_gated_sr_race.png)
- **Waveform mit Moduswechsel-Markierungen & Prell-Demos:** ![Waveform-Moduswechsel](images/03_waveform_mode_markers.png)

## UI-Details (K1–K3)

- **Zweizeilige Moduswechsel-Markierungen (K1):** Eng aufeinanderfolgende Moduswechsel weichen in der Waveform von `y = 11` auf `y = 22` aus.
- **Active-Low-Labels im NAND-Modus (K2):** Bei `mode == 1` (`NAND`) zeigen Schaltbild (`/S=…`, `/R=…`), Waveform-Spuren und Panel-Titel (`/S`, `/R`) die invertierte Notation.
- **Gesperrte Prell-Demos bei `EN=0` (K3):** Im `Gated SR`-Modus mit `EN = 0` erhalten die Prell-Buttons `.locked`, `(gesperrt)` und einen Tooltip, bleiben aber klickbar.

- **D-Latch & Prell-Demo:** ![D-Latch Prell-Demo](images/04_dlatch_bounce.png)
- **Ereignis-Log & Timeline:** ![Ereignis-Log](images/05_event_log.png)
