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

# 4. JS-Regressionstest
js = Path("sw/web_ui/app.js").read_text(encoding="utf-8")
assert "state.history[i].mode" in js and "leftPad + i * stepX" in js
assert js.index("const stepX =") < js.index("channels.forEach")
assert "history[i].mode" not in js.replace("state.history[i].mode", "")
print("SW/UI TEST SUMMARY: ALL CHECKS PASSED")
PY

if command -v node >/dev/null 2>&1; then
    node --check sw/web_ui/app.js
    echo "NODE SYNTAX CHECK: OK"
fi
