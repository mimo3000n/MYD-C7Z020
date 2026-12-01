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
    events_fn=lambda since_id, limit: {"events": backend.get_events(since_id=since_id, limit=limit)},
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
    try:
        post("/api/sweep", {"from": 5, "to": -5})
        raise AssertionError("sweep from > to haette 400 liefern muessen")
    except urllib.error.HTTPError as e:
        assert e.code == 400
    print("SW_TEST_OK")
finally:
    srv.shutdown()
    srv.server_close()
    backend.close()
PYEOF
