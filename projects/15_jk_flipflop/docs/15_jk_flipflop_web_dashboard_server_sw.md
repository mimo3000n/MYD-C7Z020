# Web-Dashboard & Dual-Backend (`sw/`) — Detaillierte Analyse

## 1. Überblick & Architektur-Konzept

Die Bedienoberfläche des JK-Flip-Flop-Analyzers läuft auf Port `8080` des Zynq-7020 (`http://192.168.50.2:8080`). Sie folgt dem Prinzip **Single Source of Truth**: HTML, CSS und JavaScript werden ausschließlich einmal unter `sw/web_ui/` gepflegt (`index.html.in`, `style.css.in`, `dashboard.js.in`) und beim Build über `scripts/bundle_ui.py` automatisch für beide Server-Backends bereitgestellt:
* **`out/ui_assets/`** für den **Python-Webserver (`sw/jk_ff_web.py`, Standard)**.
* **`out/web_ui_bundle.h`** (eingebettete C-Byte-Arrays) für den optionalen **statischen ARMv7 C-Webserver (`sw/jk_ff_web.c`)**.

## 2. Wieso Python als Standard-Backend (`sw/jk_ff_web.py`)?

Obwohl das Projekt beide Backends pflegt, ist `jk_ff_web.py` im Deployment (`./scripts/deploy.sh`) der Standard:
* **Direkter Hardware-Zugriff ohne Overhead:** Über `os.open("/dev/mem", os.O_RDWR | os.O_SYNC)` und `mmap.mmap(..., offset=0x43C00000)` liest und schreibt Python die 32-Bit-AXI-Register per `struct.unpack_from("<I", ...)` direkt im Speicher — funktional identisch zum C-Server.
* **Stabile Nebenläufigkeit:** `ThreadingHTTPServer` mit `allow_reuse_address = True`, `daemon_threads = True` und einem `threading.Lock()` um alle Registerzugriffe verhindert Blockaden durch parallele Browser-Verbindungen (Preconnect / Keep-Alive) und schützt Read-Modify-Write-Folgen vor Race Conditions.
* **Sekundenschnelle UI-Iteration:** Bei Änderungen an Layout oder JavaScript reicht `./scripts/build.sh --sw-only && ./scripts/deploy.sh --no-fpga`, ohne den FPGA neu zu laden.

## 3. REST-API-Schnittstelle

Alle Endpunkte senden `Cache-Control: no-store` und `Connection: close`, um veraltete Browser-Zustände auszuschließen.

| Endpunkt | Methode | Payload / Verhalten | Antwort |
| :--- | :---: | :--- | :--- |
| `/` oder `/index.html` | `GET` | Liefert die Dashboard-Seite (`?v=3` Cache-Buster für CSS/JS) | `text/html` |
| `/style.css`, `/dashboard.js` | `GET` | Liefert Stylesheet bzw. Frontend-Logik | `text/css` / `application/javascript` |
| `/api/status` | `GET` | Liest alle 7 AXI-Register atomar aus | JSON-Snapshot des Hardware-Zustands |
| `/api/ctrl` | `POST` | JSON mit beliebiger Teilmenge aus `enable`, `speed_sel`, `step`, `soft_reset`, `clear_cnt` (Read-Modify-Write auf `REG_CTRL`) | `{"ok": true, ...}` inkl. neuem Snapshot |
| `/api/inputs` | `POST` | JSON mit beliebiger Teilmenge aus `j`, `k`, `preset`, `clear`, `manual_clk` (Read-Modify-Write auf `REG_INPUTS`) | `{"ok": true, ...}` inkl. neuem Snapshot |

**Warum liefern `POST`-Aufrufe sofort den kompletten Status zurück?**
Weil das Dashboard die Anzeige nach jedem Tastendruck unmittelbar aus der `POST`-Antwort aktualisiert, ohne auf den nächsten $200\text{ ms}$-Poll-Zyklus warten zu müssen. Das ergibt eine extrem direkte, verzögerungsfreie Bedienung.

## 4. UI-Komponenten & Design-Entscheidungen (Wieso & Warum)

### 4.1 Dynamisches `100dvh`-Viewport-Layout

Im ursprünglichen Entwurf bestimmten feste SVG-Seitenverhältnisse die Kartenhöhe, wodurch bei Widescreen-Monitoren vertikales Scrollen nötig wurde und unterhalb der Steuerungskarte Leerraum entstand. Das finale CSS (`sw/web_ui/style.css.in`) löst dies vollständig dynamisch:
* `body` ist ein vertikaler Flex-Container mit `height: 100dvh; overflow: hidden;`.
* Topbar und Toolbar belegen nur ihre natürliche Höhe (`flex: 0 0 auto`), während `.grid` den gesamten verbleibenden Platz übernimmt (`flex: 1 1 auto; min-height: 0;`).
* Das `2 × 2`-Grid teilt Breite und Höhe exakt in `repeat(2, minmax(0, 1fr))` auf.
* Schriftgrößen und Abstände skalieren über `clamp(...)` fließend mit der Fenstergröße.
* Für sehr schmale oder extrem flache Fenster greift eine Media-Query (`@media (max-width: 980px), (max-height: 540px)`), die automatisch auf ein einspaltiges Scroll-Layout umschaltet.

### 4.2 Animiertes JK-Schaltbild (SVG)

Das Schaltbild visualisiert nicht nur die Ein- und Ausgänge, sondern auch die **inneren Rückkopplungspfade** ($Q \to K$ und $\bar{Q} \to J$ als gestrichelte Leitungen):
* Leitungen und Pin-Kreise färben sich live nach logischem Zustand (Grün = `1`, Amber = aktives `PRESET`/`CLEAR`, Rot = `INVALID`).
* Bei jedem Anstieg von `clk_cnt` (oder Klick auf `+1 CLK Step` / `Manual CLK: 1`) wird `clkFlashUntil = Date.now() + 280` gesetzt. Dadurch blitzen die `CLK`-Leitung, das Flankendreieck und der Rahmen des Flip-Flops kurz rot auf — so erkennt man selbst bei kurzen Single-Step-Impulsen visuell jede Flanke.
* Im Block selbst stehen gleichzeitig die zuletzt ausgeführte Operation (`last_op`), die kombinatorische Vorschau (`Next: ... -> Q=...`) und die charakteristische Gleichung.

### 4.3 Interaktive Live-Wahrheitstabelle

Die Tabelle deckt alle 7 Funktionsfälle (3 Vorrangfälle + 4 synchrone JK-Modi) ab:
* Die Zeile der **nächsten** Operation (`next_op`) wird vollflächig blau (bei `INVALID` rot) hervorgehoben.
* Die Zeile der **zuletzt ausgeführten** Operation (`last_op`) erhält einen grünen Indikatorpunkt (`●`).
* **Direktbedienung:** Ein Klick auf eine beliebige Tabellenzeile liest deren `data-j`, `data-k`, `data-pre` und `data-clr`-Attribute aus und sendet sie direkt an `/api/inputs`. So lassen sich alle Betriebsarten mit einem Klick durchprobieren.

### 4.4 Digital-Waveform mit Hold-Freeze & `ResizeObserver`

Die Waveform stellt alle 7 Signale (`CLK`, `J`, `K`, `PRE`, `CLR`, `Q`, `/Q`) über einen Ringpuffer (`MAX_SAMPLES = 44`) dar:
* **Warum Hold-Freeze?** Würde jeder $200\text{ ms}$-Poll ein neues Sample anhängen, liefen die Signale im angehaltenen Zustand innerhalb weniger Sekunden aus dem Bild. Stattdessen hängt `recordWaveform()` nur dann ein neues Sample an, wenn ein reales Ereignis eintritt (`clk_cnt`-Anstieg, `event_seq`-Änderung, Reset oder Wechsel eines Eingangssignals).
* **Synthetischer Taktimpuls bei Step/Auto:** Da ein 1-Takt-`clk_ce`-Impuls nur $10\text{ ns}$ dauert, wäre er beim $200\text{ ms}$-Polling nie als Pegel `1` sichtbar. Erkennt das Frontend `clkDelta > 0 && !s.manual_clk`, zeichnet es an dieser Sample-Position einen sauberen Rechteckimpuls samt vertikaler roter Edge-Linie. Bei `manual_clk` wird hingegen der echte Pegelverlauf gezeichnet.
* **Warum `ResizeObserver`?** `#wave-svg` liest über `getBoundingClientRect()` die reale Breite und Höhe seines Containers aus, setzt seine `viewBox` exakt auf `0 0 wSvg hSvg` und zeichnet alle 7 Spuren beim Ziehen des Browserfensters sofort ohne Verzerrung oder Seitenränder neu.