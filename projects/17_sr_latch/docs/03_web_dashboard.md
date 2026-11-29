# 17_sr_latch — Web-Dashboard

- **Backend (`sw/sr_latch_web.py`):** `ThreadingHTTPServer` auf `0.0.0.0:8080`, Zugriff auf `0x43C00000` über `/dev/mem` + `mmap` (`--mock` für Dry-Runs), `Cache-Control: no-store`.
- **REST-API:** `GET /api/status`, `POST /api/ctrl`, `POST /api/inputs`.
- **2x2-Layout (`sw/web_ui/`, `100dvh`):**
  - **Oben links:** Live-SVG für `NOR`, `NAND` und `Gated SR` mit orthogonalen 90°-Rückkopplungspfaden (rot bei `INVALID`).
  - **Oben rechts:** Modus- und Policy-Wahl, `S`/`R`/`EN`, `Race (11->00)`, `Prell-Demo S`/`R`, `Zähler 0`, `Soft-Reset`, LEDs und Zähler.
  - **Unten links:** Klickbare Wahrheitstabelle zum direkten Setzen von Eingängen.
  - **Unten rechts:** `<canvas>`-Waveform (`EN`, `S`, `R`, `Q`, `/Q`, `INV`, `RACE`) mit `ResizeObserver` und `Hold Freeze`.
