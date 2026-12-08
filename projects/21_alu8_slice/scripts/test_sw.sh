#!/usr/bin/env bash
# test_sw.sh - Backend, Mock, Python-Modell und BIST-Tabellen von 21_alu8_slice
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WEB_PY="$ROOT/sw/alu8_slice_web.py"

head -n 1 "$WEB_PY" | grep -q '^#!/usr/bin/env python3'
test -x "$WEB_PY"
"$WEB_PY" --help >/dev/null
python3 -m py_compile "$WEB_PY" "$ROOT/sw/alu_model.py" "$ROOT/sw/gen_tables.py"
python3 "$ROOT/sw/gen_tables.py" --check      # Tabellen passen zum Modell (TABLES_OK)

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
import alu_model as am  # noqa: E402
import alu8_slice_web as mod  # noqa: E402
from web_base import ReusableThreadingHTTPServer, make_handler  # noqa: E402

n = 0
def ok(cond, msg):
    global n
    assert cond, msg
    n += 1

# --- Modell gegen die Werte aus Verilog (tb_alu_selftest / tb_axi_alu8_slice) ---
ok(am.expected_sig(0xFFFF) == 0x4E254190, "M1: Signatur alle OPs == Verilog T1")
ok(am.expected_sig(0x0001) == 0x3E4876DC, "M2: Signatur ADD == Verilog X12")
ok(am.predict_errors(0x0001, 1, 0) == (65536, 0x0001), "M3: ADD R0 sa0")
ok(am.predict_errors(0x0002, 2, 10) == (65536, 0x0002), "M4: ADC C sa1")
ok(am.predict_errors(0x0010, 2, 9) == (117950, 0x0010), "M5: AND Z sa1 = 2*(65536-3^8)")
ok(am.first_error(0x0001, 1, 0) == (0x000001, 0xF001F000), "M6: erster Fehler wie Verilog T2")
# Injektions-Signaturen: aus Verilog-BIST (alu_selftest + Scheibenkern) uebernommen
for case, sig, fe in (((0x8421, 2, 11), 0xBF297897, (0x000000, 0xF400F500)),
                      ((0x0300, 1, 10), 0x3472AD7D, (0x080080, 0xE600E400)),
                      ((0x0010, 2, 9), 0x1AC297B2, (0x040101, 0xC001C401))):
    ok(am.expected_sig(*case) == sig and am.first_error(*case) == fe, f"M7: {case} wie Verilog")
# Linearitaet: Tabellenweg == direkte MISR ueber alle Woerter (kleine Masken, schnell)
for mask, im, isel in ((0x0101, 0, 0), (0x0C00, 1, 3), (0x2000, 2, 8)):
    m = 1 << am.INJ_POS[isel] if im else 0
    s = am.SIG_INIT
    for op in range(16):
        if (mask >> op) & 1:
            for i in range(am.N_VEC):
                w = am.word(i & 255, (i >> 8) & 255, op, i >> 16)
                s = am.misr_step(s, (w & ~m) if im == 1 else (w | m) if im == 2 else w)
    ok(s == am.expected_sig(mask, im, isel), f"M8: Tabellen == direkte MISR {mask:04x}/{im}/{isel}")
# Grenzfaelle und Scheiben
ok(am.alu(0xFF, 0x01, 0, 0) == (0x00, 0b0110, 0xF), "M9: FF+01")
ok(am.alu(0x7F, 0x01, 0, 0) == (0x80, 0b1001, 0xF), "M9: 7F+01")
ok(am.alu(0x00, 0x01, 2, 0) == (0xFF, 0b1000, 0xF), "M9: 00-01 Borgen")
ok(am.alu(0xC0, 0x00, 8, 0) == (0x80, 0b1010, 0xE), "M9: LSL ohne V")
s = am.slices(0x3C, 0x0F, 0, 0)
ok(s["h"] == 1 and s["lo"]["f"] == 0xB and s["hi"]["cin"] == 1, "M10: Scheiben 3C+0F")
ok(am.slices(0x55, 0x00, 2, 0)["lo"]["b"] == 0xF, "M10: SUB invertiert B in der Scheibe")

# --- Backend + HTTP im Mock ---
mod.MOCK_BIST_S = 0.3
backend = mod.Alu8SliceBackend(mock=True)
handler = make_handler(root / "sw" / "web_ui", root / "VERSION", backend.get_status,
                       events_fn=lambda since_id, limit: backend.events_payload(since_id=since_id, limit=limit),
                       post_handlers=mod.post_handlers(backend))
srv = ReusableThreadingHTTPServer(("127.0.0.1", 0), handler)
port = srv.server_address[1]
threading.Thread(target=srv.serve_forever, daemon=True).start()

def get(path):
    return json.loads(urllib.request.urlopen(f"http://127.0.0.1:{port}{path}", timeout=5).read().decode())

def post(path, body):
    rq = urllib.request.Request(f"http://127.0.0.1:{port}{path}", data=json.dumps(body).encode(),
                                headers={"Content-Type": "application/json"}, method="POST")
    return json.loads(urllib.request.urlopen(rq, timeout=5).read().decode())

def post_400(path, body, what):
    try:
        post(path, body)
    except urllib.error.HTTPError as e:
        ok(e.code == 400, what)
        return
    raise AssertionError(what + ": 400 erwartet")

def wait_bist():
    for _ in range(100):
        st = get("/api/status")
        if not st["selftest"]["busy"]:
            return st
        time.sleep(0.05)
    raise AssertionError("BIST endet nicht")

try:
    time.sleep(0.05)
    html = urllib.request.urlopen(f"http://127.0.0.1:{port}/", timeout=3).read().decode()
    ok("__ASSET_VER__" not in html, "H1: index.html ausgeliefert")
    for nid in ("bits-a", "bits-b", "ops", "slice-svg", "flags", "interp", "mask", "inj-sel", "btn-st-start",
                "st-sig-e", "st-first", "model-check", "js-check", "evt-tbody", "evt-ovf", "ALU-EVAL-BEGIN"):
        ok(nid in html, f"H2: {nid} in index.html")
    st = get("/api/status")
    ok("version" in st and "sw_version" in st and st["hw_ok"] == 1, "A1: Status mit Version, hw_ok")
    ok(st["selftest"]["opmask"] == 0xFFFF and st["model_check"]["ok"] == 1, "A2: Reset-Zustand")

    st = post("/api/operands", {"a": 0x3C, "b": 0x0F, "op": "ADD", "cin": 0})
    ok(st["result"]["r"] == 0x4B and st["result"]["h"] == 1 and st["model_check"]["ok"] == 1, "A3: ADD 3C+0F")
    ok(st["slices"]["lo"]["f"] == 0xB and st["slices"]["hi"]["f"] == 0x4, "A3: Scheiben-Nibbles")
    st = post("/api/operands", {"a": 0x7F, "b": 0x01})
    ok(st["result"]["flags"] == {"n": 1, "z": 0, "c": 0, "v": 1} and st["result"]["r_signed"] == -128, "A4: 7F+01")
    st = post("/api/operands", {"op": 2, "a": 0, "b": 1})
    ok(st["result"]["r"] == 0xFF and st["result"]["flags"]["c"] == 0, "A5: SUB 00-01, C=0")
    for body, what in (({"a": 256}, "A6: a > 255"), ({"op": 16}, "A6: op > 15"), ({"cin": 2}, "A6: cin > 1"),
                       ({"op": "MUL"}, "A6: unbekannter OP")):
        post_400("/api/operands", body, what)

    post("/api/ctrl", {"clear_events": 1})
    e0 = max([e["id"] for e in get("/api/events?since_id=0&limit=500")["events"]], default=0)
    post("/api/operands", {"a": 1, "b": 2, "op": 0})
    post("/api/operands", {"a": 1, "b": 2, "op": 0})          # gleicher Stand: kein neues Event
    ev = get(f"/api/events?since_id={e0}&limit=50")["events"]
    ok(len(ev) == 1 and ev[0]["r"] == 3 and ev[0]["op_name"] == "ADD", f"E1: genau 1 Event mit R=03 ({ev})")

    post("/api/operands", {"a": 0x3C, "b": 0x0F, "op": 0})
    st = post("/api/selftest", {"action": "start", "opmask": 0x0001, "inject": {"mode": 0, "sel": 0}})
    ok(st["selftest"]["busy"] == 1, "B1: BIST laeuft")
    post_400("/api/selftest", {"action": "start"}, "B2: Start waehrend BIST -> 400")
    post("/api/operands", {"a": 0x05})                       # waehrend BIST: Anzeige haelt
    ok(get("/api/status")["result"]["r"] == 0x4B, "B3: RESULT haelt waehrend BIST")
    st = wait_bist()["selftest"]
    ok(st["done"] and st["pass"] and st["sig"] == 0x3E4876DC and st["vec_cnt"] == 131072, "B4: BIST ADD pass")
    ok(st["sig_ok"] == 1 and st["err_ok"] == 1, "B4: Vorhersage stimmt")
    st = get("/api/status")
    ok(st["result"]["r"] == 0x14 and st["model_check"]["ok"] == 1, "B5: nach BIST gilt der neue Operand (05+0F)")

    st = post("/api/selftest", {"action": "start", "opmask": 0x0001, "inject": {"mode": 1, "sel": 0}})
    st = wait_bist()["selftest"]
    ok(st["err_cnt"] == 65536 and st["err_map"] == 1 and not st["pass"], "B6: R0 sa0 -> 65536")
    ok(st["first_in"] == {"a": 1, "b": 0, "op": 0, "cin": 0}, "B6: erster Fehler a=01")
    ok(st["first_out"]["exp"]["r"] == 1 and st["first_out"]["got"]["r"] == 0, "B6: erwartet 01, Kern 00")
    ok(st["sig_ok"] == 1 and st["err_ok"] == 1, "B6: Vorhersage stimmt auch mit Injektion")
    ok(st["expected"]["err_cnt"] == 65536 and st["inject"]["name"] == "R0", "B6: expected/inject")

    post("/api/selftest", {"action": "start", "opmask": 0xFFFF, "inject": {"mode": 0}})
    time.sleep(0.1)
    ok(0.0 < get("/api/status")["selftest"]["progress"] < 1.0, "B7: Fortschritt waehrend BIST")
    st = post("/api/selftest", {"action": "abort"})["selftest"]
    ok(st["aborted"] == 1 and not st["busy"] and not st["done"], "B7: Abbruch")
    post_400("/api/selftest", {"action": "stop"}, "B8: unbekannte action")
    post_400("/api/selftest", {"inject": {"mode": 1, "sel": 12}}, "B8: C4 erst in Stufe 2")
    post_400("/api/selftest", {"opmask": 0x10000}, "B8: opmask > FFFF")

    st = post("/api/ctrl", {"soft_reset": 1})
    ok(st["selftest"]["done"] == 0 and st["selftest"]["aborted"] == 0, "C1: Soft-Reset loescht BIST-Status")
    ok(st["operands"]["a"] == 0x05, "C1: Operanden bleiben")
    post_400("/api/ctrl", {"model": 1}, "C2: MODEL 1..7 erst ab Stufe 2")

    # Event-FIFO-Ueberlauf wie evt_log (64 Plaetze), ohne dass das Backend abholt
    backend._poller.stop()
    regs = backend._mock
    with backend._io_lock:
        for i in range(70):
            regs.wr(mod.REG_OPERANDS, i)
        stat = regs.rd(mod.EVT_STATUS)
    ok((stat & 0x7F) == 64 and (stat >> 15) & 1 and (stat >> 16) == 6, f"E2: FIFO voll, 6 verworfen ({stat:08x})")
    ok(backend.events_payload()["dropped"] == 6, "E2: dropped im Payload")
finally:
    srv.shutdown()
    srv.server_close()
    backend.close()
print(f"SW_TEST_OK ({n} Checks)")
PYEOF

# JS-Modell der Web-UI: MISR ueber alle Vektoren muss die Verilog-Signatur treffen
if command -v node >/dev/null 2>&1; then
  node - "$ROOT/sw/web_ui/index.html" <<'JSEOF'
const fs = require("fs");
const src = fs.readFileSync(process.argv[2], "utf8");
const m = src.match(/\/\/ ALU-EVAL-BEGIN([\s\S]*?)\/\/ ALU-EVAL-END/);
if (!m) throw new Error("ALU-EVAL-Marker fehlen");
const s8 = (v) => (v & 0x80 ? v - 256 : v);
const { aluEval, misrStep } = new Function("s8", m[1] + "; return { aluEval, misrStep };")(s8);
function sig(mask) {
  let s = 0xFFFFFFFF;
  for (let op = 0; op < 16; op++) {
    if (!((mask >> op) & 1)) continue;
    for (let i = 0; i < 131072; i++) {
      const x = aluEval(i & 255, (i >> 8) & 255, op, i >> 16);
      s = misrStep(s, (x.u << 12) | (x.f << 8) | x.r);
    }
  }
  return s >>> 0;
}
const all = sig(0xFFFF), add = sig(0x0001);
if (all !== 0x4E254190) throw new Error(`JS-Signatur ${all.toString(16)} != 4e254190`);
if (add !== 0x3E4876DC) throw new Error(`JS-Signatur ADD ${add.toString(16)} != 3e4876dc`);
console.log("UI_MODEL_OK (JS-Modell == Verilog-Signatur 4E254190)");
JSEOF
else
  echo "WARN: node fehlt - JS-Modelltest uebersprungen"
fi
