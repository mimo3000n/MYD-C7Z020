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
vm.runInContext("(() => {\n  const calls = [], seenEls = new Map();\n  const hookCtx = (g) => { if (g && typeof g.fillText === \"function\" && !g._wFill) { g._wFill = true; const of = g.fillText.bind(g); g.fillText = (t, x, y, ...r) => { calls.push({ text: String(t), x, y }); return of(t, x, y, ...r); }; } return g; };\n  if (typeof ctx !== \"undefined\") hookCtx(ctx);\n  const attachClassList = (el) => { if (!el || (el.classList && typeof el.classList.contains === \"function\")) return el; const s = new Set(); el.classList = { add: c => s.add(c), remove: c => s.delete(c), toggle: (c, f) => (f === undefined ? (s.has(c) ? (s.delete(c), false) : (s.add(c), true)) : (f ? (s.add(c), true) : (s.delete(c), false))), contains: c => s.has(c) }; return el; };\n  const mkBtn = (id, lbl) => attachClassList({ id, textContent: lbl, innerHTML: \"\", title: \"\", disabled: false });\n  const origById = document.getElementById.bind(document);\n  const extraEls = { \"btn-bounce-s\": mkBtn(\"btn-bounce-s\", \"Prell-Demo S\"), \"btn-bounce-r\": mkBtn(\"btn-bounce-r\", \"Prell-Demo R\") };\n  document.getElementById = (id) => { const el = attachClassList(origById(id) || extraEls[id] || null); if (el) { seenEls.set(id, el); if (typeof el.getContext === \"function\" && !el._wCtx) { el._wCtx = true; const og = el.getContext.bind(el); el.getContext = (...a) => hookCtx(og(...a)); } } return el; };\n  const allHtml = () => [...seenEls.values()].map(e => String(e.innerHTML || \"\") + \"\\n\" + String(e.textContent || \"\")).join(\"\\n\");\n  const baseSt = { version: \"0x17010003\", hw_version_expected: \"0x17010003\", sw_version: \"1.0.12\", build_ts_raw: \"0xF5B49121\", build_ts: \"2026-11-30 09:04:33\", mode: 1, mode_name: \"NAND\", race_policy: 0, race_policy_name: \"Q0\", s: 0, r: 0, en: 1, bounce_target: 0, s_eff: 0, r_eff: 0, en_eff: 1, q: 1, q_n: 1, q_prev: 0, invalid: 1, race_flag: 0, changed: 0, last_op: 4, last_op_name: \"INVALID\", event_seq: 1, change_cnt: 0, invalid_cnt: 1, race_cnt: 0, bounce_active: 0 };\n  applyData(baseSt); drawWaveform();\n  if (!allHtml().includes(\"/S=\")) throw new Error(\"K2 NAND SVG fehlt\");\n  if (!calls.some(c => c.text === \"/S\")) throw new Error(\"K2 NAND Spur /S fehlt\");\n  calls.length = 0;\n  applyData({ ...baseSt, mode: 0, mode_name: \"NOR\", invalid: 0, last_op: 1, last_op_name: \"HOLD\" }); drawWaveform();\n  if (allHtml().includes(\"/S=\") || !calls.some(c => c.text === \"S\")) throw new Error(\"K2 NOR fehlerhaft\");\n  state.history = Array.from({ length: 140 }, (_, i) => ({ mode: i < 130 ? 0 : (i < 132 ? 1 : 2), en: 1, s: 0, r: 0, q: 0, q_n: 1, inv: 0, race: 0 }));\n  calls.length = 0; drawWaveform();\n  const mc = calls.filter(c => c.text === \"NAND\" || c.text === \"GATED\");\n  if (!mc.some(c => c.y === 11) || !mc.some(c => c.y === 22)) throw new Error(\"K1 y=11/y=22 fehlt: \" + JSON.stringify(mc));\n  applyData({ ...baseSt, mode: 2, mode_name: \"GATED\", en: 0, en_eff: 0, invalid: 0, last_op: 6, last_op_name: \"LOCKED\" });\n  const bS = document.getElementById(\"btn-bounce-s\");\n  if (!bS.classList.contains(\"locked\") || !bS.textContent.includes(\"(gesperrt)\") || bS.disabled || !bS.title.includes(\"LOCKED\")) throw new Error(\"K3 EN=0 fehlerhaft\");\n  applyData({ ...baseSt, mode: 2, mode_name: \"GATED\", en: 1, en_eff: 1, invalid: 0, last_op: 1, last_op_name: \"HOLD\" });\n  if (bS.classList.contains(\"locked\")) throw new Error(\"K3 EN=1 locked nicht entfernt\");\n})();", sandbox);
console.log("NODE RUNTIME & CANVAS TEST: OK");
})();
NODE
fi
echo "SW/UI TEST SUMMARY: ALL CHECKS PASSED"
