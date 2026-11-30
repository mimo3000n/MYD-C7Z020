#!/usr/bin/env bash
set -euo pipefail

PROJ_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PW_VENV="${PW_VENV:-$HOME/.venvs/playwright}"
URL="http://127.0.0.1:8080"
MOCK=1
ONLY="all"
MOCK_PID=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --mock) MOCK=1; URL="http://127.0.0.1:8080"; shift ;;
        --live) MOCK=0; URL="http://192.168.50.2:8080"; shift ;;
        --url)  MOCK=0; URL="$2"; shift 2 ;;
        --only) ONLY="$2"; shift 2 ;;
        -h|--help)
            echo "Usage: ./scripts/make_screenshots.sh [--mock | --live | --url URL] [--only 01|02|03|all]"
            echo "Standard ist --mock. Hinweis: --live/--url fuehrt soft_reset und clear_cnt auf dem Board aus."
            exit 0 ;;
        *) echo "Unbekannte Option: $1" >&2; exit 2 ;;
    esac
done

cleanup() {
    [[ -n "$MOCK_PID" ]] && kill "$MOCK_PID" 2>/dev/null && wait "$MOCK_PID" 2>/dev/null || true
}
trap cleanup EXIT

if [[ ! -x "$PW_VENV/bin/python" ]] || ! "$PW_VENV/bin/python" -c "import playwright" >/dev/null 2>&1; then
    echo "Richte Playwright-venv unter $PW_VENV ein ..."
    mkdir -p "$(dirname "$PW_VENV")"
    python3 -m venv "$PW_VENV" || { echo "Fehler: python3-venv fehlt (sudo apt install -y python3-venv)." >&2; exit 1; }
    "$PW_VENV/bin/python" -m pip install -q --upgrade pip playwright
    "$PW_VENV/bin/python" -m playwright install chromium
fi
ldconfig -p | grep -q libnspr4.so || sudo "$PW_VENV/bin/python" -m playwright install-deps chromium

if [[ "$MOCK" -eq 1 ]]; then
    python3 "$PROJ_DIR/sw/sr_latch_web.py" --mock >/tmp/sr_latch_mock.log 2>&1 &
    MOCK_PID=$!
    for _ in $(seq 1 40); do
        python3 -c "import urllib.request; urllib.request.urlopen('$URL/api/status', timeout=0.5)" >/dev/null 2>&1 && break
        sleep 0.1
    done
fi
export PROJ_DIR SCREENSHOT_URL="$URL" SCREENSHOT_ONLY="$ONLY"
"$PW_VENV/bin/python" - <<'PY'
import json, os, time, urllib.request
from pathlib import Path
from playwright.sync_api import sync_playwright

proj_dir = Path(os.environ["PROJ_DIR"])
base_url = os.environ["SCREENSHOT_URL"].rstrip("/")
only = os.environ["SCREENSHOT_ONLY"]
img_dir = proj_dir / "docs" / "images"
img_dir.mkdir(parents=True, exist_ok=True)

ver_cfg = {k.strip(): v.strip() for l in (proj_dir / "VERSION").read_text().splitlines() if "=" in l and not l.strip().startswith("#") for k, v in [l.split("=", 1)]}
expected_sw = f"{ver_cfg['SW_MAJOR']}.{ver_cfg['SW_MINOR']}.{ver_cfg['SW_PATCH']}"
expected_hw = f"0x{(int(ver_cfg['HW_PROJ'],16)<<24)|(int(ver_cfg['HW_MAJOR'],16)<<16)|int(ver_cfg['HW_PATCH'],16):08X}"

READ_UI_JS = """() => {
    const st = (typeof state !== 'undefined') ? state : window.state;
    const direct = document.querySelector('#hw-badge, #hw-ver, #ver-hw, #badge-hw');
    const byText = [...document.querySelectorAll('header *, .topbar *, nav *, .badge, span, div')].find(el => el.children.length === 0 && /^HW\\s+/i.test(el.textContent.trim()));
    const hwEl = direct || byText;
    const hist = (st && Array.isArray(st.history)) ? st.history : [];
    return { hwText: hwEl ? hwEl.textContent.trim() : '', modes: hist.map(h => h.mode), qs: hist.map(h => h.q), histLen: hist.length };
}"""

def api_get(p):
    with urllib.request.urlopen(f"{base_url}{p}", timeout=2.5) as r: return json.loads(r.read().decode())

def api_post(p, body):
    req = urllib.request.Request(f"{base_url}{p}", data=json.dumps(body).encode(), headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=2.5) as r: return json.loads(r.read().decode())

def wait_bounce_done(timeout_s=3.5):
    dl = time.monotonic() + timeout_s
    while time.monotonic() < dl:
        if api_get("/api/status").get("bounce_active", 0) == 0: return
        time.sleep(0.08)
    raise AssertionError("Prell-Burst wurde nicht rechtzeitig beendet.")

def wait_ready(page, min_history=140, timeout_s=26.0):
    dl, info = time.monotonic() + timeout_s, {}
    while time.monotonic() < dl:
        info = page.evaluate(READ_UI_JS)
        if info["hwText"] and "HW -" not in info["hwText"] and "0x" in info["hwText"] and info["histLen"] >= min_history:
            page.evaluate("() => new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)))")
            return info
        time.sleep(0.12)
    raise AssertionError(f"Timeout beim Warten auf Live-Daten (min_history={min_history}): {info}")
def freeze_and_save(page, filename, validator):
    btn = page.locator("#btn-freeze, #freeze-btn, button:has-text('Hold Freeze'), button:has-text('Freeze')").first
    btn.wait_for(state="visible", timeout=3000); btn.click(); page.wait_for_timeout(180)
    page.evaluate("() => new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)))")
    snap, st = page.evaluate(READ_UI_JS), api_get("/api/status")
    assert st.get("sw_version") == expected_sw and "HW -" not in snap["hwText"] and expected_hw.lower() in snap["hwText"].lower() and snap["histLen"] >= 140
    validator(snap, st)
    out, tmp = img_dir / filename, img_dir / f".{filename}.tmp.png"
    tmp.unlink(missing_ok=True)
    try:
        page.screenshot(path=str(tmp), full_page=False)
        data = tmp.read_bytes()
        w, h = int.from_bytes(data[16:20], "big"), int.from_bytes(data[20:24], "big")
        assert data[:8] == b"\x89PNG\r\n\x1a\n" and (w, h) == (1920, 960) and len(data) > 50_000
        tmp.chmod(0o644); tmp.replace(out)
        print(f"OK: {out.relative_to(proj_dir)} ({w}x{h}, {len(data)} B, HW={expected_hw}, SW=v{expected_sw})")
    finally:
        tmp.unlink(missing_ok=True)

assert api_get("/api/status").get("sw_version") == expected_sw
with sync_playwright() as p:
    browser = p.chromium.launch(headless=True)
    page = browser.new_context(viewport={"width": 1920, "height": 960}, device_scale_factor=1).new_page()
    if only in ("all", "01"):
        api_post("/api/ctrl", {"mode": 0, "race_policy": 0, "soft_reset": 1, "clear_cnt": 1})
        page.goto(base_url, wait_until="domcontentloaded"); wait_ready(page, 115)
        api_post("/api/inputs", {"s": 1, "r": 0}); time.sleep(0.45); api_post("/api/inputs", {"s": 0, "r": 0}); wait_ready(page, 140)
        freeze_and_save(page, "01_nor_overview.png", lambda s, st: (_ for _ in ()).throw(AssertionError("Q!=1")) if st.get("q") != 1 else None)
    if only in ("all", "02"):
        api_post("/api/ctrl", {"mode": 2, "race_policy": 0, "soft_reset": 1, "clear_cnt": 1})
        page.goto(base_url, wait_until="domcontentloaded"); wait_ready(page, 115)
        api_post("/api/inputs", {"s": 1, "r": 1, "en": 1}); time.sleep(0.48); api_post("/api/inputs", {"en": 0}); time.sleep(0.45); api_post("/api/inputs", {"s": 0, "r": 0}); wait_ready(page, 140)
        freeze_and_save(page, "02_gated_sr_race.png", lambda s, st: (_ for _ in ()).throw(AssertionError("Gated-Race fehlt")) if not (st.get("mode") == 2 and st.get("race_cnt", 0) >= 1) else None)
    if only in ("all", "03"):
        api_post("/api/ctrl", {"mode": 0, "race_policy": 0, "soft_reset": 1, "clear_cnt": 1})
        page.goto(base_url, wait_until="domcontentloaded"); wait_ready(page, 20)
        for m in (1, 2, 0): api_post("/api/ctrl", {"mode": m}); time.sleep(1.25)
        api_post("/api/inputs", {"s": 1, "r": 1}); time.sleep(0.60); api_post("/api/ctrl", {"sim_release": 1}); time.sleep(0.85)
        api_post("/api/ctrl", {"mode": 2}); time.sleep(1.25)
        api_post("/api/inputs", {"s": 1, "r": 1, "en": 1}); time.sleep(0.60); api_post("/api/inputs", {"en": 0}); time.sleep(0.60); api_post("/api/inputs", {"s": 0, "r": 0}); time.sleep(0.60)
        api_post("/api/ctrl", {"mode": 0}); time.sleep(1.25)
        for tgt, exp_q in ((0, 1), (1, 0)):
            api_post("/api/inputs", {"bounce_target": tgt}); api_post("/api/ctrl", {"bounce_trig": 1}); wait_bounce_done()
            assert api_get("/api/status").get("q") == exp_q; time.sleep(0.55)
        wait_ready(page, 140)
        def check_03(s, st):
            modes, qs = s["modes"], s["qs"]
            t_idx = [i for i in range(1, len(modes)) if modes[i] != modes[i - 1]]
            min_gap, tail_q = min(b - a for a, b in zip(t_idx, t_idx[1:])), qs[t_idx[-1]:]
            assert len(t_idx) >= 5 and min_gap >= 7 and st.get("race_cnt", 0) >= 2
            assert any(tail_q[i-1] == 0 and tail_q[i] == 1 for i in range(1, len(tail_q))) and any(tail_q[i-1] == 1 and tail_q[i] == 0 for i in range(1, len(tail_q)))
            print(f"   Self-Check OK: history={s['histLen']}, transitions={len(t_idx)}, min_gap={min_gap}, races={st.get('race_cnt')}, bounce_Q=0->1->0")
        freeze_and_save(page, "03_waveform_mode_markers.png", check_03)
    browser.close()
api_post("/api/ctrl", {"mode": 0, "race_policy": 0, "soft_reset": 1})
PY
