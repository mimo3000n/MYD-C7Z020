#!/usr/bin/env bash
# test_sw.sh - Backend 19_ttl_7474 gegen das taktgenaue Mock-Modell (ohne Board)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WEB_PY="$ROOT/sw/ttl_7474_web.py"

head -n 1 "$WEB_PY" | grep -q '^#!/usr/bin/env python3'
test -x "$WEB_PY"
"$WEB_PY" --help >/dev/null
python3 -m py_compile "$WEB_PY" "$ROOT/sw/ttl7474_sim.py" "$ROOT/sw/hw_smoke.py"

python3 - "$ROOT" <<'PYEOF'
import json, sys, threading, time, urllib.error, urllib.request
from pathlib import Path
root = Path(sys.argv[1])
sys.path.insert(0, str(root / "sw"))
import ttl_7474_web as mod  # noqa: E402
from web_base import ReusableThreadingHTTPServer, make_handler  # noqa: E402

n_ok = 0
def ok(cond, msg):
    global n_ok
    assert cond, msg
    n_ok += 1

b = mod.Ttl7474Backend(mock=True)
h = make_handler(root / "sw" / "web_ui", root / "VERSION", b.get_status,
                 events_fn=lambda s, l: b.events_payload(since_id=s, limit=l),
                 post_handlers={"/api/ctrl": b.set_ctrl, "/api/pins": b.set_pins, "/api/stim": b.stim,
                                "/api/sweep": b.sweep, "/api/meta": b.meta})
srv = ReusableThreadingHTTPServer(("127.0.0.1", 0), h)
port = srv.server_address[1]
threading.Thread(target=srv.serve_forever, daemon=True).start()
def get(p): return json.loads(urllib.request.urlopen(f"http://127.0.0.1:{port}{p}", timeout=30).read())
def post(p, body):
    rq = urllib.request.Request(f"http://127.0.0.1:{port}{p}", data=json.dumps(body).encode(),
                                headers={"Content-Type": "application/json"}, method="POST")
    return json.loads(urllib.request.urlopen(rq, timeout=60).read())
def post_err(p, body):
    try:
        post(p, body)
    except urllib.error.HTTPError as e:
        return e.code
    return 200

try:
    st = get("/api/status")
    ok(st["version"] == st["hw_version_expected"] and st["hw_ok"] and st["mock"], "Version/Mock")
    ok(st["pins"] == {"d1": 0, "cp1": 0, "pre1_n": 1, "clr1_n": 1, "d2": 0, "cp2": 0, "pre2_n": 1, "clr2_n": 1}, st["pins"])
    ok(st["g1"] == [0, 1, 1, 1, 0, 1] and st["stable1"] and st["gate_run"] == 1, "Ruhezustand")
    html = urllib.request.urlopen(f"http://127.0.0.1:{port}/", timeout=5).read().decode()
    ok("__ASSET_VER__" not in html, "Cache-Buster ersetzt")
    for nid in ("schem-svg", "btn-freeze", "hw-badge", "pin-d1", "pin-clr2_n", "btn-race", "btn-gstep1",
                "sweep-strip", "hist-svg", "tt-body", "evt-tbody", "renderSchem(st)", "nandNext("):
        ok(nid in html, ("UI-Element fehlt", nid))
    st = post("/api/pins", {"d1": 1, "cp1": 1})
    ok(st["status"]["q1s"] == 1 and st["status"]["q1b"] == 1 and st["settle_last"] == 3, "Pins einzeln: Q1=1, 3 Schritte")
    post("/api/ctrl", {"soft_reset": 1, "clear_cnt": 1})
    post("/api/pins", {"d1": 0, "cp1": 0})
    post("/api/pins", {"d1": 1, "cp1": 1, "together": 1})
    st = get("/api/status")
    ok(st["osc_flag"] == 1 and st["stable1"] == 0, "together=1: Rennen, Gatter schwingt")
    st = post("/api/ctrl", {"soft_reset": 1, "clear_cnt": 1})
    ok(st["osc_flag"] == 0 and st["stable1"] == 1, "soft_reset beruhigt")
    post("/api/pins", {"d1": 0, "cp1": 0})
    st = post("/api/ctrl", {"gate_run": 0})
    st = post("/api/pins", {"d1": 1})
    ok(st["g1"] == [0, 1, 1, 1, 0, 1] and st["stable1"] == 0, "gate_run=0 friert ein")
    st = post("/api/ctrl", {"gate_steps": 2})
    ok(st["g1"] == [1, 1, 1, 0, 0, 1] and st["stable1"] == 1, ("2 Einzelschritte", st["g1"]))
    post("/api/ctrl", {"gate_run": 1})
    pat = lambda sw: "".join("N" if r["new"] else "O" if r["old"] else "X" for r in sw["results"])  # noqa: E731
    sw = post("/api/sweep", {"from": -4, "to": 3, "d": 1})
    ok(pat(sw) == "NNNNXOOO", pat(sw))
    sw = post("/api/sweep", {"from": -4, "to": 3, "d": 0})
    ok(pat(sw) == "NNNXOOOO", pat(sw))
    ok([r["beh_new"] for r in sw["results"]] == [1, 1, 1, 1, 1, 0, 0, 0], "Verhalten d=0 (setup_win 0)")
    r = post("/api/stim", {"offset": 0, "d": 0})
    ok((r["gate"], r["beh"]) == ("old", "new"), r)
    post("/api/pins", {"setup_win": 2})
    r = post("/api/stim", {"offset": 0, "d": 0})
    ok((r["gate"], r["beh"], r["setup"]) == ("old", "old", 1), ("Setup-Fenster 2 + Policy halten", r))
    st = get("/api/status")
    ok(st["setup_win"] == 2 and st["pins"]["d1"] == 1, "Fenster-Byte aendert Pins nicht")
    post("/api/pins", {"setup_win": 0})
    post("/api/ctrl", {"jit_en": 1, "jit_p": 1, "clear_cnt": 1})
    mt = post("/api/meta", {"runs": 400})
    ok(mt["unresolved"] == 0 and 0.5 < mt["p_q1"] < 0.85, ("Meta p_q1", mt["p_q1"]))
    ok(mt["fit"] and 1.5 < mt["fit"]["tau_steps"] < 3.5, ("tau", mt["fit"]))
    post("/api/ctrl", {"jit_en": 0})
    ok(post_err("/api/sweep", {"from": 3, "to": -3}) == 400, "sweep from > to -> 400")
    ok(post_err("/api/sweep", {"from": -64, "to": 64, "repeat": 64}) == 400, "zu grosser Sweep -> 400")
    # Gatterlaufzeit und Traegheit (ab HW 0x1902)
    for nid in ("gate-dly", "btn-inert"):
        ok(nid in html, ("UI-Element fehlt", nid))
    ok(post_err("/api/ctrl", {"gate_dly": 16}) == 400, "gate_dly 16 -> 400")
    st = post("/api/ctrl", {"gate_dly": 4, "gate_inert": 0, "soft_reset": 1})
    ok((st["gate_dly"], st["gate_n"], st["gate_inert"]) == (4, 4, 0), "CTRL gate_dly=4, Transport")
    sw = post("/api/sweep", {"from": -16, "to": 12, "d": 1})
    ok(pat(sw) == "N" * 13 + "X" * 7 + "O" * 9, ("Transport n=4: Rennfenster 7 Schritte", pat(sw)))
    post("/api/ctrl", {"gate_inert": 1, "soft_reset": 1})
    sw = post("/api/sweep", {"from": -16, "to": 12, "d": 1})
    ok(pat(sw) == "N" * 16 + "X" + "O" * 12, ("Traegheit n=4: Rennfenster 1 Schritt", pat(sw)))
    post("/api/ctrl", {"jit_en": 1, "jit_p": 1})
    mi = post("/api/meta", {"runs": 300})
    post("/api/ctrl", {"gate_inert": 0, "soft_reset": 1})
    mtr = post("/api/meta", {"runs": 300})
    ok(mi["fit"] and mtr["fit"] and mi["fit"]["tau_gates"] < mtr["fit"]["tau_gates"],
       ("tau in Laufzeiten: Traegheit < Transport", mi["fit"], mtr["fit"]))
    print(f"     n=4, p=1/4: tau Traegheit {mi['fit']['tau_gates']:.2f}, Transport {mtr['fit']['tau_gates']:.2f} Laufzeiten,"
          f" P(Q=1) {mi['p_q1']:.2f} / {mtr['p_q1']:.2f}")
    st = post("/api/ctrl", {"jit_en": 0, "gate_dly": 0, "gate_inert": 0, "soft_reset": 1})
    ok(st["gate_n"] == 1 and st["stable1"] == 1, "zurueck auf Laufzeit 1")
    # Laufzeit je Gatter und Flanke (ab HW 0x1903)
    for nid in ("btn-gd", "gd-grid"):
        ok(nid in html, ("UI-Element fehlt", nid))
    ok(st["gate_gd_en"] == 0 and st["gate_gd"] == [[1, 1]] * 6, ("GDLY nach Start", st["gate_gd"]))
    ok(post_err("/api/ctrl", {"gate_gd": [[1, 5]] + [[1, 1]] * 5}) == 400, "gate_gd 5 -> 400")
    ok(post_err("/api/ctrl", {"gate_gd": [[1, 1]] * 5}) == 400, "gate_gd mit 5 Paaren -> 400")
    post("/api/ctrl", {"gate_dly": 2, "soft_reset": 1})
    sw2 = pat(post("/api/sweep", {"from": -8, "to": 6, "d": 1}))
    st = post("/api/ctrl", {"gate_dly": 0, "gate_gd": [[2, 2]] * 6, "gate_gd_en": 1, "soft_reset": 1})
    ok((st["gate_gd_en"], st["gate_n"], st["gate_gd"][3]) == (1, 4, [2, 2]), "GDLY alle 2/2, Zeitbasis 4")
    swg = pat(post("/api/sweep", {"from": -8, "to": 6, "d": 1}))
    ok(swg == sw2, ("alle 2/2 = gemeinsame Laufzeit 2", swg, sw2))
    base = [[1, 1]] * 6
    st = post("/api/ctrl", {"gate_gd": base, "soft_reset": 1})
    s11 = post("/api/stim", {"offset": -16, "d": 1})["settle"]
    post("/api/ctrl", {"gate_gd": base[:4] + [[3, 1], [1, 1]], "soft_reset": 1})
    s31 = post("/api/stim", {"offset": -16, "d": 1})["settle"]
    ok(s31 == s11 + 2, ("G5 steigend 3: Einschwingen 2 Schritte laenger", s11, s31))
    bias = {}
    post("/api/ctrl", {"jit_en": 1, "jit_p": 1})
    for name, g5, g6 in (("G5 langsam", [3, 3], [1, 1]), ("G6 langsam", [1, 1], [3, 3])):
        post("/api/ctrl", {"gate_gd": base[:4] + [g5, g6], "soft_reset": 1})
        bias[name] = post("/api/meta", {"runs": 300})
    ok(all(m["fit"] is None or m["fit"]["tau_gates"] is None for m in bias.values()), "tau_gates je Gatter = None")
    print("     je Gatter, p=1/4: " + ", ".join(f"{k}: P(Q=1) {m['p_q1']:.2f}" for k, m in bias.items()))
    st = post("/api/ctrl", {"jit_en": 0, "gate_gd": base, "gate_gd_en": 0, "soft_reset": 1})
    ok(st["gate_gd_en"] == 0 and st["gate_n"] == 1 and st["stable1"] == 1, "zurueck auf gemeinsame Laufzeit 1")
    # Unruhe-Profil FF1 (ab HW 0x1904)
    ok("meta-prof" in html, ("UI-Element fehlt", "meta-prof"))
    r = post("/api/stim", {"offset": -8, "d": 1})
    ok(r.get("prof") == {"tg": [1, 1, 0, 1, 1, 1], "t_in": 2, "t_out": 4, "g2lo": 2}, ("Profil D->1 sauber", r.get("prof")))
    sw = post("/api/sweep", {"from": -1, "to": 1, "d": 1})
    ok(all("prof" not in x for x in sw["results"]), "Sweep liest kein Profil")
    post("/api/ctrl", {"jit_en": 1, "jit_p": 1, "gate_gd": base, "gate_gd_en": 1, "soft_reset": 1})
    pa = post("/api/meta", {"runs": 300})["profile"]
    post("/api/ctrl", {"gate_gd": base[:4] + [[3, 3], [1, 1]], "soft_reset": 1})
    p5 = post("/api/meta", {"runs": 300})["profile"]
    tg = pa["tg_mean"]
    ok(tg[2] + tg[3] > tg[4] + tg[5], ("Rennen: Eingangslatch wechselt oefter als Ausgangslatch", tg))
    ok(pa["g2lo_hi"]["p_q1"] in (None, 1.0), ("G2 meist 0 -> Q = 1", pa["g2lo_hi"]))
    ok(abs(p5["t_in_mean"] - pa["t_in_mean"]) < 1.0 and p5["dt_out_mean"] > pa["dt_out_mean"] + 1.0,
       ("G5 3/3: Eingangslatch gleich, Ausgangslatch spaeter", pa["t_in_mean"], p5["t_in_mean"], pa["dt_out_mean"], p5["dt_out_mean"]))
    print(f"     Profil p=1/4: Wechsel {tg}, Eingang ruhig nach {pa['t_in_mean']}, Ausgang +{pa['dt_out_mean']}"
          f" (G5 3/3: +{p5['dt_out_mean']})")
    post("/api/ctrl", {"jit_en": 0, "gate_gd": base, "gate_gd_en": 0, "soft_reset": 1})
    post("/api/ctrl", {"soft_reset": 1, "clear_events": 1})
    post("/api/pins", {"d1": 0, "cp1": 0, "pre1_n": 0})
    post("/api/pins", {"pre1_n": 1})
    ev = get("/api/events?limit=50")
    evs = ev["events"]
    i = next(k for k, e in enumerate(evs) if e["q1b"] == 1)
    ok(evs[i]["q1s"] == 0 and evs[i]["busy1"] == 1, ("PRE: Verhalten zuerst, Gatter noch unruhig", evs[i]))
    ok(any(e["q1s"] == 1 and e["busy1"] == 0 for e in evs[i:]), "PRE: Gatter folgt in Ruhe")
    ok(all(e["t_us"] < 1000.0 for e in evs), ("Zeitbasis nach soft_reset", [e["t_us"] for e in evs[:3]]))
    # Event-Log-Pause (SW 0.4.2): meta/sweep schreiben statt der Events eine Zeile "nicht protokolliert"
    post("/api/ctrl", {"soft_reset": 1, "clear_events": 1})
    post("/api/meta", {"runs": 20})
    ev = get("/api/events?limit=50")
    notes = [e for e in ev["events"] if "note" in e]
    ok(len(notes) == 1 and ev["events"][-1] is notes[0] and notes[0]["note"].startswith("Meta 20 Rennen: ")
       and notes[0]["suppressed"] > 20 and ev["overflow"] == 0 and ev["dropped"] == 0,
       ("meta: nur eine Zeile, FIFO danach leer", ev))
    last = notes[0]["id"]
    post("/api/sweep", {"from": -2, "to": 2, "repeat": 2})
    ev = get(f"/api/events?since_id={last}&limit=50")["events"]
    ok(len(ev) == 1 and ev[0]["note"].startswith("Sweep -2 … 2 ×2: "), ("sweep: eine Zeile", ev))
    last = ev[0]["id"]
    post("/api/stim", {"offset": -8, "d": 1})
    ev = get(f"/api/events?since_id={last}&limit=50")["events"]
    ok(ev and all("note" not in e for e in ev) and get("/api/status")["evt_dropped"] == 0,
       ("einzelner Stimulus wird weiter protokolliert", ev))
finally:
    srv.shutdown()
    b.close()
print(f"SW_TEST_OK ({n_ok} Checks)")
PYEOF

# hw_smoke.py unveraendert gegen das Mock-Modell (gleiche Registerkarte wie das Board)
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/common_py"
cp "$ROOT/sw/hw_smoke.py" "$ROOT/VERSION" "$TMP/"
cat > "$TMP/common_py/fpga_common.py" <<PYEOF
import sys
sys.path.insert(0, "$ROOT/sw")
from ttl7474_sim import Ttl7474Sim
def decode_usr_access_ts(raw): return "mock"
def _ver():
    kv = dict(l.strip().split("=", 1) for l in open("$ROOT/VERSION") if "=" in l)
    return int(f'{int(kv["HW_PROJ"]):02d}{int(kv["HW_MAJOR"]):02d}{int(kv["HW_PATCH"]):04d}', 16)
class DevMemRegFile(Ttl7474Sim):
    def __init__(self, base_addr, span=0x10000):
        super().__init__(hw_version=_ver())
PYEOF
SMOKE="$(python3 "$TMP/hw_smoke.py" --runs 200)"
echo "$SMOKE" | grep -q '^ALL_OK$' || { echo "$SMOKE"; echo "HW_SMOKE_MOCK_FEHLER"; exit 1; }
echo "HW_SMOKE_MOCK_OK"
