#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

python3 -m py_compile sw/sr_latch_web.py

python3 - <<'PY'
import importlib.util, json, subprocess, sys, time, urllib.request
from pathlib import Path

spec = importlib.util.spec_from_file_location("srv", "sw/sr_latch_web.py")
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

# 1. Mock-Tests (Fehler 1 sim_release, Fehler 3 INVALID, changed-Paritaet)
hw = mod.SrLatchHw(mock=True, ver_info=mod.load_version_info(Path(".")))
hw.write_inputs({"s": 1, "r": 1, "en": 1})
hw.write_ctrl({"sim_release": 1})
st = hw.read_state()
assert st["race_flag"] == 1 and st["race_cnt"] == 1 and st["invalid"] == 0, st

hw.write_ctrl({"mode": 1})
hw.write_inputs({"s": 0, "r": 0, "en": 1})
hw.write_ctrl({"sim_release": 1})
st = hw.read_state()
assert st["race_flag"] == 1 and st["race_cnt"] == 2 and st["mode"] == 1, st

hw.write_inputs({"s": 0, "r": 0, "en": 1})
st = hw.read_state()
assert st["invalid"] == 1 and st["invalid_cnt"] == 3, st

hw.write_ctrl({"mode": 0})
hw.write_inputs({"s": 1, "r": 0})
assert hw.read_state()["changed"] == 1
hw.write_inputs({"s": 0, "r": 0})
assert hw.read_state()["changed"] == 1

# 2. Hardware-Pfad-Simulation (Fehler 2: Neustart + Moduswechsel-Register-Sync)
class FakeBoardHw(mod.SrLatchHw):
    def __init__(self, regs):
        super().__init__(mock=True)
        self.mock = False
        self.regs = regs
    def _rd32(self, off): return self.regs.get(off, 0)
    def _wr32(self, off, val):
        self.regs[off] = val & 0xFFFFFFFF
        if off == mod.REG_CTRL and ((val & 0x10) or (val & 0x3) != self.regs.get("_mode", 0)):
            self.regs["_mode"] = val & 0x3
            self.regs[mod.REG_INPUTS] = 0x7 if (val & 0x3) == 1 else 0x4

regs = {mod.REG_CTRL: 0x1, mod.REG_INPUTS: 0x7, "_mode": 1}  # Board steht auf NAND
restarted = FakeBoardHw(regs)  # Simuliert Prozess-Neustart (--no-fpga)
restarted.write_ctrl({"race_policy": 2})
assert (regs[mod.REG_CTRL] & 0x3) == 1 and (regs[mod.REG_CTRL] & 0x10) == 0, hex(regs[mod.REG_CTRL])
restarted.write_inputs({"s": 0})  # /S=0 klicken -> /R=1 muss aus HW erhalten bleiben!
assert regs[mod.REG_INPUTS] == 0x6, hex(regs[mod.REG_INPUTS])


# 2b. Event-Log 32-Bit-Wraparound-Test (0xFFFFFF00 -> 0x00000100 = +5.12 us)
wrap_hw = mod.SrLatchHw(mock=True, start_poller=False)
wrap_hw._push_ring_event(0xFFFFFF00, (1 << 16) | (2 << 6) | 0x1, 0xFFFFFF80)
wrap_hw._push_ring_event(0x00000100, (2 << 16) | (3 << 6) | 0x2, 0x00000120)
evs = wrap_hw.read_events(since_id=0)["events"]
assert len(evs) == 2 and abs(evs[1]["dt_us"] - 5.12) < 0.01, evs
wrap_hw.close()

# 2c. FakeBoardHw inkl. FIFO-Drain (TS -> DATA -> POP)
class FakeFifoHw(mod.SrLatchHw):
    def __init__(self, r):
        super().__init__(mock=True, start_poller=False); self.mock = False; self.r = dict(r); self.r.setdefault(mod.REG_VERSION, 0x17020000); self.popped = 0
    def _rd32(self, off): return self.r.get(off, 0)
    def _wr32(self, off, val):
        if off == mod.REG_EVT_CTRL and (val & 1): self.popped += 1; self.r[mod.REG_EVT_STATUS] &= ~0x7F
fh = FakeFifoHw({mod.REG_EVT_STATUS: 0x00028001, mod.REG_EVT_TS: 1000, mod.REG_EVT_DATA: (5<<16)|(2<<6)|1, mod.REG_TIME_NOW: 1050})
f_res = fh.read_events()
assert fh.popped == 1 and f_res["events"][0]["op"] == "SET" and f_res["overflow"] == 1 and f_res["dropped"] == 2, f_res
fh.close()

# 3. HTTP-API-Integrationstest gegen sr_latch_web.py --mock
proc = subprocess.Popen([sys.executable, "sw/sr_latch_web.py", "--mock", "--port", "18080"],
                        stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
try:
    for _ in range(30):
        try:
            with urllib.request.urlopen("http://127.0.0.1:18080/api/status", timeout=0.5) as r:
                assert r.status == 200
                break
        except Exception:
            time.sleep(0.05)
    else:
        raise RuntimeError("Mock-Server auf 18080 nicht gestartet")

    def post(path, body):
        req = urllib.request.Request(f"http://127.0.0.1:18080{path}",
                                     data=json.dumps(body).encode(),
                                     headers={"Content-Type": "application/json"})
        with urllib.request.urlopen(req, timeout=1.0) as r:
            assert r.status == 200
            return json.loads(r.read())

    post("/api/inputs", {"s": 1, "r": 1, "en": 1})
    res = post("/api/ctrl", {"sim_release": 1})
    assert res["race_flag"] == 1 and res["race_cnt"] == 1, res

    post("/api/ctrl", {"mode": 3, "clear_events": 1})
    d1 = post("/api/inputs", {"d": 1, "en": 1})
    assert d1["mode"] == 3 and d1["mode_name"] == "DLATCH" and d1["q"] == 1 and d1["invalid"] == 0, d1
    d0 = post("/api/inputs", {"d": 0, "en": 0})
    assert d0["q"] == 1 and d0["last_op_name"] == "LOCKED", d0
    with urllib.request.urlopen("http://127.0.0.1:18080/api/events?since=0&limit=500", timeout=1.0) as r:
        evp = json.loads(r.read())
        assert len(evp["events"]) >= 2 and "t_us" in evp["events"][-1], evp
finally:
    proc.terminate()
    proc.wait(timeout=3)

print("SW/UI PYTHON & API TEST: OK")
PY

# 4. Echter JS-Laufzeittest unter Node (DOM + Canvas2D Mock)
if command -v node >/dev/null 2>&1; then
    node --check sw/web_ui/app.js
    node - <<'NODE'
const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");

const elems = new Map();
function makeEl(id) {
  if (!elems.has(id)) {
    const listeners = {};
    elems.set(id, {
      id, textContent: "", innerHTML: "", className: "",
      style: {}, dataset: {}, listeners,
      classList: { toggle() {}, add() {}, remove() {} },
      querySelector() { return makeEl(id + ".child"); }, appendChild() {}, replaceChildren() {}, setAttribute() {},
      addEventListener(ev, fn) { (listeners[ev] ||= []).push(fn); },
      parentElement: { getBoundingClientRect: () => ({ width: 640, height: 280 }) },
    });
  }
  return elems.get(id);
}

const calls = [];
let dash = [], depth = 0, curX = 0, curY = 0;
const vLines = [], texts = [];
const ctx = {
  setTransform() {}, clearRect() { vLines.length = 0; texts.length = 0; }, beginPath() {}, stroke() {},
  setLineDash(d) { dash = [...d]; },
  save() { depth++; },
  restore() { depth--; dash = []; },
  moveTo(x, y) { curX = x; curY = y; },
  lineTo(x, y) { if (Math.abs(x - curX) < 0.01 && Math.abs(y - curY) > 50) vLines.push(x); curX = x; curY = y; },
  fillText(t) { texts.push(t); },
};
makeEl("wave-canvas").getContext = () => ctx;

const sandbox = {
  window: { devicePixelRatio: 1 },
  document: {
    getElementById: (id) => makeEl(id), createElement: (tag) => makeEl(tag),
    querySelectorAll: () => [],
  },
  ResizeObserver: class { observe() {} },
  setInterval: () => 0,
  fetch: async (url, opts) => {
    calls.push({ url, body: opts ? JSON.parse(opts.body) : null });
    return {
      ok: true,
      json: async () => ({
        version: "0x17010003", hw_version_expected: "0x17010003", sw_version: "1.0.8",
        mode: 2, race_policy: 0, s: 0, r: 0, en: 0, en_eff: 0, s_eff: 1, r_eff: 1,
        q: 0, q_n: 1, invalid: 0, race_flag: 1, event_seq: 9, last_op_name: "RACE",
        change_cnt: 0, invalid_cnt: 1, race_cnt: 1,
      }),
    };
  },
};

vm.createContext(sandbox);
vm.runInContext(fs.readFileSync("sw/web_ui/app.js", "utf8"), sandbox);

const base = {
  version: "0x17010003", hw_version_expected: "0x17010003", sw_version: "1.0.8",
  race_policy: 0, s: 0, r: 0, en: 1, en_eff: 1, s_eff: 0, r_eff: 0,
  q: 0, q_n: 1, invalid: 0, race_flag: 0, event_seq: 1, last_op_name: "INIT",
  change_cnt: 0, invalid_cnt: 0, race_cnt: 0,
};
sandbox.applyData({ ...base, mode: 0 });
assert.equal(makeEl("btn-race").textContent, "Race (11→00)");
sandbox.applyData({ ...base, mode: 1 });
assert.equal(makeEl("btn-race").textContent, "Race (00→11)");
sandbox.applyData({ ...base, mode: 2 });
assert.equal(makeEl("btn-race").textContent, "Race (EN 1→0)");

assert.equal(depth, 0);
assert.deepEqual(dash, []);
assert.equal(vLines.length, 2);
assert.ok(texts.includes("NAND") && texts.includes("GATED"));

(async () => {
  calls.length = 0;
  await makeEl("btn-race").listeners.click[0]();
  assert.equal(calls.length, 3);
  assert.deepEqual(calls[0], { url: "/api/inputs", body: { s: 1, r: 1, en: 1 } });
  assert.deepEqual(calls[1], { url: "/api/inputs", body: { en: 0 } });
  assert.deepEqual(calls[2], { url: "/api/inputs", body: { s: 0, r: 0 } });
  
// K1_K2_K3_TESTS
vm.runInContext(fs.readFileSync("tests/ui_k.test.js", "utf8"), sandbox, { filename: "tests/ui_k.test.js" });
console.log("NODE RUNTIME & CANVAS TEST: OK");
})();
NODE
fi
# --- Shebang & Direct-Exec Check ---
WEB_PY="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/sw/sr_latch_web.py"
FIRST_LINE="$(head -n 1 "$WEB_PY")"
if [[ "$FIRST_LINE" != "#!/usr/bin/env python3" ]]; then
    echo "FAIL: $WEB_PY Zeile 1 muss '#!/usr/bin/env python3' sein (gefunden: '$FIRST_LINE')" >&2
    exit 1
fi
if [[ ! -x "$WEB_PY" ]]; then
    echo "FAIL: $WEB_PY ist nicht ausführbar (chmod +x fehlt)" >&2
    exit 1
fi
"$WEB_PY" --help >/dev/null
echo "SHEBANG & DIRECT-EXEC TEST: OK"

echo "SW/UI TEST SUMMARY: ALL CHECKS PASSED"
