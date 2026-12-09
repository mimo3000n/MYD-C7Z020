#!/usr/bin/env bash
# test_sw.sh - Backend im Mock: Aufruf, API, Modell, Events, Fehlerfaelle
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WEB_PY="$ROOT/sw/mux_web.py"

head -n 1 "$WEB_PY" | grep -q '^#!/usr/bin/env python3'
test -x "$WEB_PY"
"$WEB_PY" --help >/dev/null
python3 -m py_compile "$WEB_PY"

python3 - "$ROOT" <<'PYEOF'
import json, sys, threading, time, urllib.error, urllib.request
from pathlib import Path
root = Path(sys.argv[1])
sys.path.insert(0, str(root / "sw"))
import mux_web as mod  # noqa: E402
from web_base import ReusableThreadingHTTPServer  # noqa: E402

n_ok = 0
def ok(cond, msg):
    global n_ok
    assert cond, msg
    n_ok += 1

ok(mod.pdep(1, 0x8001) == 0x0001 and mod.pdep(2, 0x8001) == 0x8000, "pdep sparse mask")
ok(mod.pdep(3, 0x0030) == 0x0030 and mod.pdep(0xFF, 0) == 0, "pdep x[5:4] / mask 0")
spec = mod.IO_SPEC
for grp in ("inputs", "outputs", "cfg"):
    used = 0
    for f in spec[grp]:
        m = ((1 << f["width"]) - 1) << f["lsb"]
        ok(used & m == 0 and m <= (0xFF if grp == "cfg" else 0xFFFF), f"IO_SPEC {grp}.{f['name']} Lage")
        used |= m

backend = mod.CoreBackend(mock=True)
srv = ReusableThreadingHTTPServer(("127.0.0.1", 0), mod.make_app_handler(backend))
port = srv.server_address[1]
threading.Thread(target=srv.serve_forever, daemon=True).start()
base = f"http://127.0.0.1:{port}"
def get(path):
    return json.loads(urllib.request.urlopen(base + path, timeout=3).read().decode())
def post(path, body):
    rq = urllib.request.Request(base + path, data=json.dumps(body).encode(),
                                headers={"Content-Type": "application/json"}, method="POST")
    return json.loads(urllib.request.urlopen(rq, timeout=3).read().decode())

try:
    time.sleep(0.05)
    html = urllib.request.urlopen(base + "/", timeout=3).read().decode()
    ok("__ASSET_VER__" not in html, "Cache-Buster ersetzt")
    for nid in ("btn-freeze", "hw-badge", "sw-badge", "in-bits", "out-bits", "tt-body", "ev-body", "btn-step"):
        ok(f'id="{nid}"' in html, f"index.html: id {nid}")
    st = get("/api/status")
    ok(st["sw_version"] and st["version"].startswith("0x"), "status: Versionen")
    ok(st["spec"] == json.loads(json.dumps(spec)), "status: spec = IO_SPEC")
    post("/api/ctrl", {"soft_reset": 1, "clear_events": 1})
    for x in (0x0000, 0x1234, 0xFFFF, 0xA5C3):
        st = post("/api/inputs", {"x": x, "mask": 0})
        y, err, _ = mod.core_model(x, st["cfg"])
        ok(st["x"] == x and st["y"] == y, f"x={x:#06x}: y wie core_model")
    evs = get("/api/events?since_id=0&limit=50")["events"]
    ys = [mod.core_model(x, 0)[0] for x in (0x0000, 0x0000, 0x1234, 0xFFFF, 0xA5C3)]
    n_exp = sum(1 for a, b in zip(ys, ys[1:]) if a != b)
    ok(len(evs) == n_exp and evs[-1]["status_16"] == ys[-1], f"{n_exp} Events (je Aenderung von y), da: {len(evs)}")
    post("/api/inputs", {"x": 0, "mask": 0x8001})
    post("/api/ctrl", {"clear_cnt": 1})
    st = post("/api/ctrl", {"step": 1})
    ok(st["x"] == 0x0001 and st["auto_cnt"] == 1, "step 1 -> x[0]")
    st = post("/api/ctrl", {"step": 1})
    ok(st["x"] == 0x8000 and st["auto_cnt"] == 2, "step 2 -> x[15]")
    st = post("/api/ctrl", {"run": 1, "div": 20})
    a0 = st["auto_cnt"]
    st = get("/api/status")
    ok(st["run"] == 1 and st["div"] == 20 and st["auto_cnt"] > a0, "run zaehlt im Mock")
    ok(st["y"] == mod.core_model(st["x"], st["cfg"])[0], "run: x und y aus SNAP passen zusammen")
    nev = len(get("/api/events?since_id=0&limit=2000")["events"])
    get("/api/status")
    ok(len(get("/api/events?since_id=0&limit=2000")["events"]) == nev, "run: keine Events aus y")
    st = post("/api/ctrl", {"run": 0, "clear_cnt": 1})
    ok(st["auto_cnt"] == 0 and st["run"] == 0, "clear_cnt + run aus")
    if spec["cfg"]:
        st = post("/api/cfg", {spec["cfg"][0]["name"]: 1})
        ok(st["cfg"] & 1 == 1, "cfg ueber benanntes Feld")
    f0 = spec["inputs"][0]
    st = post("/api/inputs", {"mask": 0, f0["name"]: 1})
    ok(st["in"][f0["name"]] == 1, "Eingang ueber benanntes Feld")
    st = post("/api/ctrl", {"soft_reset": 1})
    ok((st["x_in"], st["mask"], st["cfg"], st["run"]) == (0, 0, 0, 0), "soft_reset")
    for path, body in (("/api/ctrl", {"div": 40}), ("/api/inputs", {"mask": 0x10000}), ("/api/cfg", {"cfg": 256})):
        try:
            post(path, body)
            ok(False, f"{path} {body} haette 400 liefern muessen")
        except urllib.error.HTTPError as e:
            ok(e.code == 400, f"{path}: 400")
finally:
    srv.shutdown()
    backend.close()
print(f"SW tests passed ({n_ok} checks)")
PYEOF
