#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WEB_PY="$ROOT/sw/d_flipflop_web.py"

head -n 1 "$WEB_PY" | grep -q '^#!/usr/bin/env python3'
test -x "$WEB_PY"
"$WEB_PY" --help >/dev/null
python3 -m py_compile "$WEB_PY"

python3 - "$ROOT" <<'PYEOF'
import json
import sys
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path

root = Path(sys.argv[1])
sys.path.insert(0, str(root / "sw"))
import d_flipflop_web as mod  # noqa: E402
from web_base import ReusableThreadingHTTPServer, make_handler  # noqa: E402

backend = mod.DFlipFlopBackend(mock=True)
web_dir = root / "sw" / "web_ui"
ver_path = root / "VERSION"
handler = make_handler(
    web_dir,
    ver_path,
    backend.get_status,
    events_fn=lambda since_id, limit: backend.events_payload(since_id=since_id, limit=limit),
    post_handlers={
        "/api/ctrl": backend.set_ctrl,
        "/api/inputs": backend.set_inputs,
        "/api/stim": backend.stim,
        "/api/sweep": backend.sweep,
    },
)
srv = ReusableThreadingHTTPServer(("127.0.0.1", 0), handler)
port = srv.server_address[1]
t = threading.Thread(target=srv.serve_forever, daemon=True)
t.start()

try:
    time.sleep(0.05)
    html = urllib.request.urlopen(f"http://127.0.0.1:{port}/", timeout=3).read().decode()
    assert "__ASSET_VER__" not in html
    for nid in ("schem-svg", "schem-nand", "btn-view-block", "btn-view-nand", "nw-g2", "nd-foot", "renderNand(st)"):
        assert nid in html, nid
    raw = urllib.request.urlopen(f"http://127.0.0.1:{port}/api/status", timeout=3).read().decode()
    st = json.loads(raw)
    assert "version" in st and "sw_version" in st
    req = urllib.request.Request(
        f"http://127.0.0.1:{port}/api/inputs",
        data=json.dumps({"d_in": 1, "en_in": 1}).encode(),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    urllib.request.urlopen(req, timeout=3).read()
    ev_raw = urllib.request.urlopen(f"http://127.0.0.1:{port}/api/events?limit=10", timeout=3).read().decode()
    ev = json.loads(ev_raw)
    assert "events" in ev

    def post(path, body):
        rq = urllib.request.Request(f"http://127.0.0.1:{port}{path}", data=json.dumps(body).encode(),
                                    headers={"Content-Type": "application/json"}, method="POST")
        return json.loads(urllib.request.urlopen(rq, timeout=5).read().decode())

    # Stimulus: Modell muss die Fenstergrenzen wie die Hardware treffen
    for mode, ce in ((1, 0), (2, 1)):
        post("/api/ctrl", {"mode": mode, "ce_en": ce, "viol_policy": 0})
        post("/api/inputs", {"setup_win": 4, "hold_win": 3, "rst_in": 0, "en_in": 0})
        sw = post("/api/sweep", {"from": -8, "to": 8, "d": 1})
        pat = "".join("S" if r["setup"] else "H" if r["hold"] else "." for r in sw["results"])
        assert pat == ".....SSSSHHH.....", (mode, pat)
        assert (sw["setup_win"], sw["hold_win"], sw["mode"]) == (4, 3, mode)
    r = post("/api/stim", {"offset": -10, "d": 1})
    assert (r["setup"], r["hold"], r["q"], r["offset"]) == (0, 0, 1, -10), r
    r = post("/api/stim", {"offset": 10, "d": 1})
    assert (r["setup"], r["hold"], r["q"]) == (0, 0, 0), r
    post("/api/ctrl", {"mode": 2, "ce_en": 0})
    r = post("/api/stim", {"offset": -1, "d": 1})
    assert (r["setup"], r["hold"]) == (0, 0), r
    post("/api/ctrl", {"mode": 0})
    r = post("/api/stim", {"offset": 0, "d": 1})
    assert (r["setup"], r["hold"], r["q"]) == (0, 0, 1), r
    # LFSR-Statistik: Policy 3, je Offset 32 Laeufe -> in Verletzungen beide Q-Werte, sonst fest
    post("/api/ctrl", {"mode": 1, "ce_en": 0, "viol_policy": 3})
    post("/api/inputs", {"setup_win": 4, "hold_win": 3, "rst_in": 0, "en_in": 0})
    sw = post("/api/sweep", {"from": -6, "to": 6, "d": 1, "repeat": 32})
    assert sw["repeat"] == 32 and len(sw["results"]) == 13, sw
    for r in sw["results"]:
        viol = -3 <= r["offset"] <= 3
        assert r["n"] == 32 and (r["su_n"] + r["ho_n"]) == (32 if viol else 0), r
        assert (0 < r["q1"] < 32) if viol else r["q1"] in (0, 32), r
    try:
        post("/api/sweep", {"from": -64, "to": 64, "repeat": 64})
        raise AssertionError("zu grosser Sweep haette 400 liefern muessen")
    except urllib.error.HTTPError as e:
        assert e.code == 400
    post("/api/ctrl", {"viol_policy": 0})
    try:
        post("/api/sweep", {"from": 5, "to": -5})
        raise AssertionError("sweep from > to haette 400 liefern muessen")
    except urllib.error.HTTPError as e:
        assert e.code == 400
    # Event-Flags: viol_hit/cdc_hit gelten fuer DAS Event, viol_flag bleibt sticky
    def events_since(eid):
        u = f"http://127.0.0.1:{port}/api/events?since_id={eid}&limit=50"
        return json.loads(urllib.request.urlopen(u, timeout=3).read().decode())["events"]
    post("/api/ctrl", {"mode": 2, "ce_en": 1, "viol_policy": 1, "clear_cnt": 1, "clear_events": 1})
    last = max([e["id"] for e in events_since(0)], default=0)
    post("/api/inputs", {"setup_win": 4, "hold_win": 3, "d_in": 0, "en_in": 0})
    post("/api/inputs", {"d_in": 1})
    post("/api/ctrl", {"viol_policy": 0})
    post("/api/inputs", {"d_in": 0})
    ev = events_since(last)[-3:]
    assert [e["viol_hit"] for e in ev] == [1, 1, 0], ev
    assert [e["viol_flag"] for e in ev] == [1, 1, 1], ev
    assert [e["cdc_hit"] for e in ev] == [1, 1, 1], ev
    # HW-Pfad von _evt_hits: Toggle-Vergleich ab 0x18030000, sticky Flags davor
    with backend._evt_lock:
        saved, backend._evt_tgl_prev = backend._evt_tgl_prev, None
        seq = [backend._evt_hits(st16, True) for st16 in (0x0180, 0x0380, 0x0380, 0x0780, 0x0580)]
        assert seq == [(0, 0), (1, 0), (0, 0), (0, 1), (1, 0)], seq
        assert backend._evt_hits(0x0180, False) == (1, 1)
        backend._evt_tgl_prev = saved
    # EVT_STATUS: common-Layout ab 0x18040000 (overflow Bit 15), davor Bit 8
    with backend._evt_lock:
        assert backend._note_evt_status((7 << 16) | (1 << 15) | 64, 0x18040000) == 64
        assert (backend._evt_overflow, backend._evt_dropped) == (1, 7)
        assert backend._note_evt_status((3 << 16) | (1 << 8) | 64, 0x18030000) == 64
        assert (backend._evt_overflow, backend._evt_dropped) == (1, 3)
        backend._evt_overflow, backend._evt_dropped = 0, 0
    evr = json.loads(urllib.request.urlopen(f"http://127.0.0.1:{port}/api/events?since_id=0&limit=1", timeout=3).read().decode())
    assert evr.get("overflow") == 0 and evr.get("dropped") == 0, evr
    st = json.loads(urllib.request.urlopen(f"http://127.0.0.1:{port}/api/status", timeout=3).read().decode())
    assert st.get("evt_overflow") == 0 and st.get("evt_dropped") == 0, st
    assert 'id="evt-ovf"' in html
    # soft_reset startet den evt_log-Zeitzaehler neu (Mock wie HW): ohne reset_time() laege t_us um 42,9 s zu hoch
    for d in (1, 0):
        backend.set_inputs({"d_in": d})
    t_before = backend.get_events(since_id=0, limit=1000)[-1]["t_us"]
    backend.set_ctrl({"soft_reset": 1})
    backend.set_inputs({"d_in": 1})
    ev_after = backend.get_events(since_id=0, limit=1000)[-1]
    assert ev_after["t_us"] < min(t_before, 1e6), (t_before, ev_after["t_us"])
    print("SW_TEST_OK")
finally:
    srv.shutdown()
    srv.server_close()
    backend.close()
PYEOF

# 6-NAND-Ansicht: nandEval() muss stabiler Fixpunkt der 6 Gattergleichungen sein
# und eine steigende Flanke wie ein D-FF uebernehmen.
if command -v node >/dev/null 2>&1; then
  node - "$ROOT/sw/web_ui/index.html" <<'JSEOF'
const fs = require("fs");
const src = fs.readFileSync(process.argv[2], "utf8");
const m = src.match(/\/\/ NAND-EVAL-BEGIN([\s\S]*?)\/\/ NAND-EVAL-END/);
if (!m) throw new Error("NAND-EVAL-Marker fehlen");
const nandEval = new Function(m[1] + "; return nandEval;")();
const N = (...a) => (a.every(Boolean) ? 0 : 1);
const K = ["g1", "g2", "g3", "g4", "g5", "g6"];
const eq = (a, b) => K.every(k => a[k] === b[k]);
function settle(s, d, clk) {
  for (let i = 0; i < 32; i++) {
    const t = { ...s };
    t.g1 = N(t.g4, t.g2); t.g2 = N(t.g1, clk); t.g3 = N(t.g2, clk, t.g4);
    t.g4 = N(t.g3, d); t.g5 = N(t.g2, t.g6); t.g6 = N(t.g3, t.g5);
    if (eq(t, s)) return s;
    s = t;
  }
  throw new Error("Gatter schwingen");
}
let n = 0;
for (const d of [0, 1]) for (const clk of [0, 1]) for (const q of [0, 1]) {
  const s = nandEval(d, clk, q);
  if (!eq(settle(s, d, clk), s)) throw new Error(`kein Fixpunkt d=${d} clk=${clk} q=${q}`);
  n++;
}
for (const q0 of [0, 1]) for (const d of [0, 1]) {
  let s = settle(nandEval(d, 0, q0), d, 1);            // steigende Flanke
  if (s.g5 !== d || s.g6 !== 1 - d || !eq(s, nandEval(d, 1, d))) throw new Error(`Flanke q0=${q0} d=${d}`);
  s = settle(s, 1 - d, 1);                             // D wechselt bei CLK=1
  if (s.g5 !== d) throw new Error(`D-Durchgriff bei CLK=1 q0=${q0} d=${d}`);
  s = settle(s, 1 - d, 0);                             // fallende Flanke
  if (s.g5 !== d || !eq(s, nandEval(1 - d, 0, d))) throw new Error(`fallende Flanke q0=${q0} d=${d}`);
  n += 3;
}
console.log(`NAND_VIEW_OK (${n} Checks)`);
JSEOF
else
  echo "WARN: node fehlt - 6-NAND-Logiktest uebersprungen"
fi
