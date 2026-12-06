#!/usr/bin/env bash
# test_sw.sh - Backend gegen den Mock: alle API-Routen, Fehlerfaelle, Auswertung
# (Aliasing, dt, Drift, RNG-Statistik) und Regression mit Board-Messwerten vom 03.12.2026.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WEB_PY="$ROOT/sw/cdc_ringosc_web.py"

head -n 1 "$WEB_PY" | grep -q '^#!/usr/bin/env python3'
test -x "$WEB_PY"
"$WEB_PY" --help >/dev/null
python3 -m py_compile "$WEB_PY"

python3 - "$ROOT" <<'PYEOF'
import json
import sys
import threading
import urllib.error
import urllib.request
from pathlib import Path

root = Path(sys.argv[1])
sys.path.insert(0, str(root / "sw"))
import cdc_ringosc_web as mod  # noqa: E402
from web_base import ReusableThreadingHTTPServer, make_handler, load_version_info  # noqa: E402

n_ok = 0
def check(cond, msg):
    global n_ok
    if not cond:
        raise AssertionError(msg)
    n_ok += 1

# --- A: reine Auswertung, Board-Messwerte vom 03.12.2026 als Regression ---
check(abs(mod.counted_toggle_rate(54.3e6) - 54.3e6) < 1, "A1: unter fs zaehlt jede Flanke")
check(abs(mod.counted_toggle_rate(108.6e6) - 91.4e6) < 1e3, "A2: Aliasing bei 108,6 MHz -> 91,4 M/s")
# Zeilen 1 und 4 liefen direkt nacheinander; ihre Ringfrequenz ist aus dem k=5-Zaehler
# (ohne Aliasing, exakt) zurueckgerechnet: 33 924 459 / 10 s * 32 = 108,558 MHz.
f_k5 = 33_924_459 / 10.0 * 32
board = [  # (ro_hz, k, cdc, dis) bei 10 s Fenster
    (f_k5, 0, 914_307_145, 10_043_939),
    (108_547_104, 0, 914_346_802, 10_065_015),
    (108_556_528, 1, 542_748_087, 4_971_673),
    (f_k5, 5, 33_924_459, 313_902),
]
for hz, k, cdc, dis in board:
    a = mod.window_analysis(hz, k, 10.0, cdc, dis)
    check(91.0 <= a["dt_ps"] <= 93.5, f"A3: Board k={k}: dt={a['dt_ps']:.2f} ps")
    # Im Aliasing-Bereich (k=0) ist die Zaehlung 2*fs - f: Frequenzfehler wirken ~1,2-fach verstaerkt.
    check(abs(a["cnt_dev_ppm"]) < 300, f"A4: Board k={k}: Zaehlung {a['cnt_dev_ppm']:.0f} ppm neben Erwartung")
    check(a["aliasing"] == (k == 0), f"A5: Aliasing-Kennung k={k}")
pts = [{"hz": 1e8 * (1 - 400e-6 * (t - 50)), "temp_c": t, "vccint_v": 1.0} for t in range(45, 61)]
f = mod.drift_fit(pts)
check(abs(f["tempco_ppm_per_c"] + 400) < 1, f"A6: Drift-Fit trifft -400 ppm/C ({f['tempco_ppm_per_c']})")
check(mod.drift_fit(pts[:5])["tempco_ppm_per_c"] is None, "A7: zu wenig Punkte -> kein Koeffizient")
st = mod.rng_stats([0, 1] * 256, [0x55555555] * 16)
check(st["serial_corr"] < -0.9, "A8: Wechselmuster 0101 -> starke negative Korrelation")
check(st["longest_run"] == 1, "A9: laengster Lauf 1")

# --- B: Backend im Mock ueber HTTP ---
backend = mod.RingOscBackend(mock=True, start_poller=False)
handler = make_handler(root / "sw" / "web_ui", root / "VERSION", backend.get_status,
                       events_fn=lambda s, n: backend.events_payload(since_id=s, limit=n),
                       post_handlers=mod.post_handlers(backend))
srv = ReusableThreadingHTTPServer(("127.0.0.1", 0), handler)
port = srv.server_address[1]
threading.Thread(target=srv.serve_forever, daemon=True).start()
base = f"http://127.0.0.1:{port}"

def get(path):
    return json.loads(urllib.request.urlopen(base + path, timeout=3).read().decode())

def post(path, body, expect=200):
    req = urllib.request.Request(base + path, data=json.dumps(body).encode(),
                                 headers={"Content-Type": "application/json"}, method="POST")
    try:
        r = urllib.request.urlopen(req, timeout=5)
        code, obj = r.status, json.loads(r.read().decode())
    except urllib.error.HTTPError as e:
        code, obj = e.code, json.loads(e.read().decode())
    check(code == expect, f"{path} {body}: HTTP {code}, erwartet {expect} ({obj})")
    return obj

def tick(s, n=1):
    for _ in range(n):
        post("/api/mock", {"skip_s": s})
        backend.sample_once()
        backend._capture_rng()
        backend.heatseq_step()

try:
    html = urllib.request.urlopen(base + "/", timeout=3).read().decode()
    check("__ASSET_VER__" not in html, "B1: Dashboard ausgeliefert, Cache-Buster ersetzt")
    for nid in ("hw-badge", "sw-badge", "btn-freeze", "freq-canvas", "rng-canvas", "win-tbl", "evt-tbl",
                "btn-ro", "k-sel", "btn-win", "btn-kseries", "btn-rng-sweep", "exp-sel", "kpi-dt", "kpi-tc",
                "bti-bar", "heat-pill", "btn-heat-0", "btn-heat-3", "btn-heat-all", "btn-heat-off", "ref-sel",
                "btn-dutdc", "mexp-sel", "hper-sel", "seq-s", "btn-heatseq", "bti-info"):
        check(f'id="{nid}"' in html, f"B1b: Dashboard-Element {nid}")
    s = get("/api/status")
    ver = load_version_info(root / "VERSION")
    check(s["version"] == ver["hw_version_expected"] == s["hw_version_expected"], "B2: Mock-HW = VERSION")
    check(s["layout_ok"] and s["mock"], "B3: layout_ok, mock")
    check(s["ro_en"] == 0 and s["div_k"] == 10 and s["rng_exp"] == 4 and s["win_ms"] == 1000, "B4: Reset-Werte")
    check(s["temp_c"] is not None and 40 < s["temp_c"] < 60 and 0.95 < s["vccint_v"] < 1.05, "B5: XADC im Mock")

    post("/api/window", {"ms": 100}, expect=400)                    # Ring aus
    post("/api/ctrl", {"div_k": 24}, expect=400)
    post("/api/ctrl", {"rng_exp": 16}, expect=400)
    s = post("/api/ctrl", {"ro_en": 1, "div_k": 1})
    check(s["ro_en"] == 1 and s["ro_hz"] == 0, "B6: erstes Torfenster noch nicht gueltig")
    tick(1.1)
    tick(1.1, 3)
    s = get("/api/status")
    check(1.08e8 < s["ro_hz"] < 1.09e8 and s["freq_valid"], f"B7: RO ~108,6 MHz ({s['ro_hz']})")
    check(290 < s["stage_delay_ps"] < 320, "B8: Stufenlaufzeit ~307 ps")
    check(not s["aliasing"] and abs(s["async_toggle_hz"] - s["ro_hz"] / 2) < 1, "B9: k=1 unter fs")
    h = post("/api/history", {})
    check(len(h["freq"]) == 3, f"B10: angeschnittenes erstes Torfenster verworfen ({len(h['freq'])} Punkte)")

    post("/api/window", {"ms": 0}, expect=400)
    post("/api/window", {"ms": 2000})
    check(get("/api/status")["win_busy"] == 1, "B11: Fenster laeuft")
    tick(2.2)
    s = get("/api/status")
    w = s["last_window"]
    check(s["win_done"] == 1 and w is not None and w["k"] == 1 and w["win_ms"] == 2000, "B12: Fenster fertig, erfasst")
    check(abs(w["dt_ps"] - mod.MOCK_DT_PS) < 0.5 and not w["aliasing"], f"B13: dt {w['dt_ps']:.2f} ps")
    post("/api/ctrl", {"div_k": 0, "one_ff": 1})
    post("/api/window", {"ms": 1000})
    tick(1.2)
    w = get("/api/status")["last_window"]
    check(w["k"] == 0 and w["one_ff"] == 1 and w["aliasing"], "B14: k=0 als Aliasing markiert")
    check(abs(w["dt_ps"] - mod.MOCK_DT_PS) < 0.5 and w["cdc"] < w["true_edges"] * 0.9, "B15: dt aus wahren Flanken")
    check(len(post("/api/history", {})["windows"]) == 2, "B16: zwei Fenster in der Historie")
    h = post("/api/history", {"clear": "freq"})
    check(h["freq"] == [] and len(h["windows"]) == 2, "B16b: clear=freq laesst die Fenster stehen")
    # B27: Regression Dashboard-Serie: naechstes Fenster startet, bevor der Poller das fertige abgeholt hat
    post("/api/ctrl", {"div_k": 2, "one_ff": 0})
    post("/api/window", {"ms": 500})
    post("/api/mock", {"skip_s": 0.7})                      # fertig, aber kein sample_once dazwischen
    post("/api/ctrl", {"div_k": 3})
    post("/api/window", {"ms": 500})
    tick(0.7)
    ks = [w["k"] for w in post("/api/history", {})["windows"]]
    check(ks[-2:] == [2, 3], f"B27: kein Fenster verloren bei schneller Folge ({ks})")

    post("/api/mock", {"temp_c": 62.0})
    tick(1.0, 60)
    d = get("/api/status")["drift"]
    check(d["tempco_ppm_per_c"] is not None and abs(d["tempco_ppm_per_c"] - mod.MOCK_TC_PPM_PER_C) < 40,
          f"B17: Temperaturkoeffizient aus der Historie ({d})")

    # RNG-Modell wie am Board: kurze Abstaende deterministisch (Schwebung), ab exp 13 unkorreliert
    post("/api/ctrl", {"rng_en": 1, "rng_exp": 13, "clear": 1})
    post("/api/rng", {"clear": 1})
    tick(0.05, 300)
    r = post("/api/rng", {})
    check(r["n_bits"] >= 8192 and 0.45 < r["ones_frac"] < 0.55, "B18: RNG-Bits gesammelt, Bias klein")
    check(abs(r["serial_corr"]) < 0.06 and abs(r["yield"] - 0.25) < 0.02, f"B19: exp 13 unkorreliert, Ausbeute ~0,25 ({r})")
    check(150 < r["chi2_bytes"] < 380, f"B19b: Chi2 der Bytes plausibel ({r['chi2_bytes']:.0f})")
    for e, lo, hi in ((0, 0.4, 1.0), (4, -1.0, -0.3)):
        post("/api/ctrl", {"rng_exp": e, "clear": 1})
        post("/api/rng", {"clear": 1})
        tick(0.002, 300)
        r = post("/api/rng", {})
        check(lo < r["serial_corr"] < hi, f"B26: exp {e}: Korrelation {r['serial_corr']:+.3f} wie am Board")
    r = post("/api/rng", {"clear": 1})
    check(r["n_bits"] == 0, "B20: RNG-Puffer geloescht")

    ev = get("/api/events?since=0")
    kinds = {(e["ro_en"], e["win_busy"], e["win_done"]) for e in ev["events"]}
    check((1, 1, 0) in kinds and (1, 0, 1) in kinds, "B21: Event-Log zeigt Fensterstart und -ende")
    check(ev["overflow"] == 0 and ev["dropped"] == 0, "B22: kein Ueberlauf")
    post("/api/ctrl", {"rng_en": 0})                                  # sonst laeuft RNG_CNT sofort weiter
    s = post("/api/ctrl", {"clear": 1, "clear_events": 1})
    check(s["cdc_cnt"] == 0 and s["rng_cnt"] == 0 and s["win_done"] == 0, "B23: clear")
    post("/api/ctrl", {"ro_en": 0})
    tick(1.0, 3)
    s = get("/api/status")
    check(s["ro_hz"] == 0 and s["freq_valid"] == 1, "B24: Ring aus -> RO_FREQ 0, freq_valid bleibt (wie RTL)")
    # B25: Regression Board 03.12.2026: nach Ring-Pause darf kein angeschnittenes Torfenster in den Verlauf
    post("/api/history", {"clear": 1})
    tick(1.1 - backend._mockhw.now() % 1.0)      # kurz nach einer Torgrenze einschalten, wie am Board
    post("/api/ctrl", {"ro_en": 1})
    tick(0.3)                                    # erste Abfrage sieht noch das leere Torfenster davor
    tick(0.5, 12)
    h = post("/api/history", {})["freq"]
    check(len(h) >= 4 and all(p["hz"] > 1.08e8 for p in h), f"B25: kein Teilwert nach Ring-Pause ({[int(p['hz']) for p in h]})")

    # --- C: BTI-Steuerung (CTRL2 0x40) und Heizgruppen-Sequenz ---
    b = get("/api/status")["bti"]
    check(b["ok"] and b["ctrl2"] == 0 and b["heat_en"] == 0 and b["ref_mode"] == "off", "C1: CTRL2 nach Reset 0")
    check(b["groups_total"] == 4 and b["ff_per_group"] == mod.MOCK_HEAT_FF and not b["foreign"], "C2: BTI_INFO, nicht extern")
    post("/api/ctrl2", {"heat_en": 16}, expect=400)
    post("/api/ctrl2", {"meas_exp": 16}, expect=400)
    post("/api/ctrl2", {"ref_mode": "dauernd"}, expect=400)
    b = post("/api/ctrl2", {"ref_mode": "cont"})["bti"]
    check(b["ctrl2"] == 0x004 and b["ref_mode"] == "cont", "C3: REF dauernd = 0x004 (wie bti_run.sh)")
    tick(1.1, 3)
    s = get("/api/status")
    b = s["bti"]
    check(b["ref_hz"] > s["ro_hz"] > 0 and abs(b["dut_ref_ppm"] + mod.MOCK_REF_PPM) < 150,
          f"C4: REF ~7300 ppm schneller ({b['dut_ref_ppm']})")
    v0 = s["vccint_v"]
    b = post("/api/ctrl2", {"heat_en": 0x5})["bti"]
    check(b["ctrl2"] == 0x504 and b["heat_groups"] == 2 and b["heat_on"] == 1, "C5: Gruppen 0 und 2 = 0x504")
    check(post("/api/ctrl2", {"dut_dc": 1, "meas_exp": 3})["bti"]["ctrl2"] == 0x535, "C6: dut_dc und meas_exp feldweise")
    b = post("/api/ctrl2", {"dut_dc": 0, "meas_exp": 0, "ref_mode": "burst"})["bti"]
    check(b["ctrl2"] == 0x502 and b["ref_mode"] == "burst", "C7: Burst ersetzt dauernd")
    s = get("/api/status")
    mh = backend._mockhw
    check(abs((mh.vccint_v - mh.vcc()) - 2 * mod.MOCK_HEAT_MV_PER_GROUP * 1e-3) < 1e-9 and s["vccint_v"] < v0 + 0.002,
          f"C8: 2 Heizgruppen senken VCCINT im Mock um {2 * mod.MOCK_HEAT_MV_PER_GROUP:.2f} mV")
    ev = get("/api/events?since=0")["events"]
    check(any(e["heat_on"] and e["ref_burst"] for e in ev), "C9: Heizer und REF-Burst im Event-Log")
    backend._wr32(mod.REG_CTRL2, 0xF04)                   # wie bti_run.sh per devmem
    check(get("/api/status")["bti"]["foreign"], "C10: fremde Aenderung erkannt")
    check(not post("/api/ctrl2", {"heat_en": 0})["bti"]["foreign"], "C11: eigener Schreibzugriff quittiert")
    post("/api/heatseq", {"start": 1, "dwell_s": 0.5}, expect=400)
    b = post("/api/heatseq", {"start": 1, "dwell_s": 2})["bti"]
    check(b["seq"]["running"] and b["seq"]["n"] == 11 and b["ctrl2"] == 0x004, f"C12: Sequenz startet mit Basis 0x004 ({b})")
    post("/api/ctrl2", {"heat_en": 1}, expect=400)       # waehrend der Sequenz gesperrt
    post("/api/heatseq", {"start": 1}, expect=400)
    on_vals = []
    for _ in range(52):
        tick(0.5)
        c2 = get("/api/status")["bti"]["ctrl2"]
        if not on_vals or on_vals[-1] != c2:
            on_vals.append(c2)
    b = get("/api/status")["bti"]
    check(not b["seq"]["running"] and not b["seq"]["stopped"] and len(b["seq"]["log"]) == 11, f"C13: Sequenz fertig ({b['seq']})")
    check(on_vals == [0x004, 0x104, 0x004, 0x204, 0x004, 0x404, 0x004, 0x804, 0x004, 0xF04, 0x004],
          f"C14: Reihenfolge G0..G3, alle ({[hex(v) for v in on_vals]})")
    labels = [x["label"] for x in b["seq"]["log"]]
    check(labels[0] == "Basis" and labels[1] == "G0 an" and labels[-2] == "alle an", f"C15: Protokoll {labels}")
    ev = get("/api/events?since=0")["events"]
    rises = sum(1 for a, c in zip(ev, ev[1:]) if c["heat_on"] and not a["heat_on"])
    check(rises >= 5, f"C16: fuenf Heizphasen im Event-Log ({rises})")
    post("/api/heatseq", {"start": 1, "dwell_s": 2})
    tick(2.5)
    b = post("/api/heatseq", {"stop": 1})["bti"]
    check(not b["seq"]["running"] and b["seq"]["stopped"] and b["heat_en"] == 0, "C17: Stopp schaltet den Heizer aus")
    # --- D: periodisches Heizen (CTRL2[15:12], ab HW 0x2004) ---
    post("/api/ctrl2", {"heat_per": 13}, expect=400)
    b = post("/api/ctrl2", {"heat_en": 0xF, "heat_per": 7, "ref_mode": "cont"})["bti"]
    check(b["per_ok"] and b["heat_per"] == 7 and b["ctrl2"] == 0x7F04, f"D1: heat_per=7 -> CTRL2 0x7F04 ({b['ctrl2_hex']})")
    check(abs(b["heat_period_s"] - 2 ** 27 / 1e8) < 1e-9 and b["heat_phase"] == 1, "D2: Periode 1,34 s, Start mit an")
    tick(0.7)
    b = get("/api/status")["bti"]
    check(b["heat_phase"] == 0 and backend._mockhw.heat_groups() == 0, "D3: nach halber Periode aus (Mock)")
    tick(0.7)
    check(get("/api/status")["bti"]["heat_phase"] == 1, "D4: naechste Periode wieder an")
    b = post("/api/heatseq", {"start": 1, "dwell_s": 2})["bti"]
    check(b["heat_per"] == 0 and b["ctrl2"] == 0x004, "D5: Sequenz heizt dauernd (heat_per geloescht)")
    post("/api/heatseq", {"stop": 1})
    post("/api/ctrl2", {"ref_mode": "off", "heat_per": 0})
    # --- E: soft_reset startet den evt_log-Zeitzaehler neu (Mock wie HW); ohne reset_time() +42,9 s ---
    def ring_puls():
        post("/api/ctrl", {"ro_en": 1}); tick(0.2)
        post("/api/ctrl", {"ro_en": 0}); tick(0.2)
    tick(5)
    ring_puls()
    ev = get("/api/events?since=0&limit=500")["events"]
    check(bool(ev), "E1: Events vor soft_reset")
    t_vor, id_vor = ev[-1]["t_us"], ev[-1]["id"]
    post("/api/ctrl", {"soft_reset": 1}); tick(0.3)
    ring_puls()
    ev2 = [e for e in get("/api/events?since=0&limit=500")["events"] if e["id"] > id_vor]
    t_nach = ev2[-1]["t_us"] if ev2 else -1.0
    check(t_vor > 5e6 and 0 <= t_nach < 2e6, f"E2: Event-Zeit nach soft_reset neu ab 0 ({t_vor/1e6:.2f} s -> {t_nach/1e6:.2f} s)")
    print(f"SW_TEST_OK ({n_ok} Checks)")
finally:
    srv.shutdown()
    srv.server_close()
    backend.close()
PYEOF

# Rechenfunktionen des Dashboards (CALC-BEGIN/END) muessen mit der Python-Auswertung uebereinstimmen
if command -v node >/dev/null 2>&1; then
  REF=$(python3 -c "
import sys; sys.path.insert(0, '$ROOT/sw'); import cdc_ringosc_web as m
print(' '.join(str(m.counted_toggle_rate(f)) for f in (1e6, 54.3e6, 99.9e6, 108.6e6, 150e6, 230e6)))")
  node - "$ROOT/sw/web_ui/index.html" "$REF" <<'JSEOF'
const fs = require("fs");
const src = fs.readFileSync(process.argv[2], "utf8");
const m = src.match(/\/\/ CALC-BEGIN[^\n]*\n([\s\S]*?)\/\/ CALC-END/);
if (!m) throw new Error("CALC-Marker fehlen");
const C = new Function(m[1] + "; return {countedRate, toggleRate, median, findDips, fmtHz, fmtInterval};")();
const ref = process.argv[3].split(" ").map(Number);
const fr = [1e6, 54.3e6, 99.9e6, 108.6e6, 150e6, 230e6];
let n = 0;
fr.forEach((f, i) => { if (Math.abs(C.countedRate(f) - ref[i]) > 1e-3) throw new Error(`countedRate(${f})`); n++; });
if (C.toggleRate(108.6e6, 3) !== 108.6e6 / 8) throw new Error("toggleRate"); n++;
const hz = Array.from({length: 40}, () => 108.5e6); hz[12] = 108.5e6 * (1 - 900e-6); hz[30] = 108.5e6 * (1 - 300e-6);
const d = C.findDips(hz); if (d.length !== 1 || d[0] !== 12) throw new Error(`findDips ${d}`); n++;
if (C.fmtInterval(13) !== "81.9 µs" || C.fmtInterval(0) !== "10 ns") throw new Error(`fmtInterval ${C.fmtInterval(13)}`); n++;
if (C.fmtHz(108.6021e6) !== "108.6021 MHz") throw new Error(`fmtHz ${C.fmtHz(108.6021e6)}`); n++;
console.log(`CALC_OK (${n} Checks)`);
JSEOF
else
  echo "WARN: node fehlt - JS-Rechentest uebersprungen"
fi
