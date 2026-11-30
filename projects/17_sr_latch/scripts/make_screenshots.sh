#!/usr/bin/env bash
set -euo pipefail

PROJ_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
URL="http://192.168.50.2:8080"
URL_SET=0
MOCK=0
ONLY="all"
MOCK_PID=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --mock) MOCK=1; shift ;;
        --url)  URL="$2"; URL_SET=1; shift 2 ;;
        --only) ONLY="$2"; shift 2 ;;
        -h|--help)
            echo "Usage: $0 [--mock] [--url http://192.168.50.2:8080] [--only 01|02|03|all]"
            exit 0
            ;;
        *) echo "Unbekannte Option: $1" >&2; exit 2 ;;
    esac
done

cleanup() {
    if [[ -n "$MOCK_PID" ]] && kill -0 "$MOCK_PID" 2>/dev/null; then
        kill "$MOCK_PID" 2>/dev/null || true
        wait "$MOCK_PID" 2>/dev/null || true
    fi
}
trap cleanup EXIT

if [[ "$MOCK" -eq 1 ]]; then
    [[ "$URL_SET" -eq 0 ]] && URL="http://127.0.0.1:8080"
    python3 "$PROJ_DIR/sw/sr_latch_web.py" --mock >/tmp/sr_latch_mock.log 2>&1 &
    MOCK_PID=$!
    for _ in $(seq 1 30); do
        if python3 -c "import urllib.request; urllib.request.urlopen('$URL/api/status', timeout=0.5)" >/dev/null 2>&1; then
            break
        fi
        sleep 0.1
    done
fi

if ! python3 -c "import playwright" >/dev/null 2>&1; then
    echo "Installiere playwright + chromium in aktueller Python-Umgebung ..."
    python3 -m pip install -q playwright
    python3 -m playwright install chromium
fi
if ! ldconfig -p | grep -q libnspr4.so; then
    sudo "$(which python3)" -m playwright install-deps chromium
fi

export PROJ_DIR SCREENSHOT_URL="$URL" SCREENSHOT_ONLY="$ONLY"

python3 - <<'PY'
import json
import os
import time
import urllib.request
from pathlib import Path
from playwright.sync_api import sync_playwright

proj_dir = Path(os.environ["PROJ_DIR"])
base_url = os.environ["SCREENSHOT_URL"].rstrip("/")
only = os.environ["SCREENSHOT_ONLY"]
img_dir = proj_dir / "docs" / "images"
img_dir.mkdir(parents=True, exist_ok=True)

ver_cfg = {}
for line in (proj_dir / "VERSION").read_text(encoding="utf-8").splitlines():
    line = line.strip()
    if line and not line.startswith("#") and "=" in line:
        k, v = line.split("=", 1)
        ver_cfg[k.strip()] = v.strip()

expected_sw = f"{ver_cfg['SW_MAJOR']}.{ver_cfg['SW_MINOR']}.{ver_cfg['SW_PATCH']}"
expected_hw_val = (int(ver_cfg["HW_PROJ"], 16) << 24) | (int(ver_cfg["HW_MAJOR"], 16) << 16) | int(ver_cfg["HW_PATCH"], 16)
expected_hw = f"0x{expected_hw_val:08X}"

READ_UI_JS = """() => {
    const st = (typeof state !== 'undefined') ? state : window.state;
    const direct = document.querySelector('#hw-badge, #hw-ver, #ver-hw, #badge-hw');
    const byText = [...document.querySelectorAll('header *, .topbar *, nav *, .badge, span, div')]
        .find(el => el.children.length === 0 && /^HW\\s+/i.test(el.textContent.trim()));
    const hwEl = direct || byText;
    return {
        hwText: hwEl ? hwEl.textContent.trim() : '',
        modes: (st && Array.isArray(st.history)) ? st.history.map(h => h.mode) : [],
        histLen: (st && Array.isArray(st.history)) ? st.history.length : 0
    };
}"""

def api_get(path):
    with urllib.request.urlopen(f"{base_url}{path}", timeout=2.5) as r:
        return json.loads(r.read().decode("utf-8"))

def api_post(path, payload):
    req = urllib.request.Request(
        f"{base_url}{path}",
        data=json.dumps(payload).encode("utf-8"),
        headers={"Content-Type": "application/json"},
    )
    with urllib.request.urlopen(req, timeout=2.5) as r:
        return json.loads(r.read().decode("utf-8"))

def wait_bounce_done(timeout_s=3.0):
    deadline = time.monotonic() + timeout_s
    while time.monotonic() < deadline:
        if api_get("/api/status").get("bounce_active", 0) == 0:
            return
        time.sleep(0.08)
    raise AssertionError("Prell-Burst (bounce_active) wurde nicht rechtzeitig beendet.")

def wait_ready(page, min_history=140, timeout_s=26.0):
    deadline = time.monotonic() + timeout_s
    info = {}
    while time.monotonic() < deadline:
        info = page.evaluate(READ_UI_JS)
        if (
            info["hwText"]
            and "HW -" not in info["hwText"]
            and "0x" in info["hwText"]
            and info["histLen"] >= min_history
        ):
            page.evaluate("() => new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)))")
            return info
        time.sleep(0.12)
    raise AssertionError(f"Timeout beim Warten auf Live-Daten (min_history={min_history}): {info}")

def freeze_and_save(page, filename, validator):
    btn = page.locator("#btn-freeze, #freeze-btn, button:has-text('Hold Freeze'), button:has-text('Freeze')").first
    btn.wait_for(state="visible", timeout=3000)
    btn.click()
    page.wait_for_timeout(180)
    page.evaluate("() => new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)))")

    snap_state = page.evaluate(READ_UI_JS)
    status = api_get("/api/status")
    assert status.get("sw_version") == expected_sw, (
        f"SW-Version Mismatch: API={status.get('sw_version')} != VERSION={expected_sw}"
    )
    assert "HW -" not in snap_state["hwText"] and expected_hw.lower() in snap_state["hwText"].lower(), (
        f"Ungültiges HW-Badge: {snap_state['hwText']!r} (erwartet {expected_hw})"
    )
    assert snap_state["histLen"] >= 140, f"Zu wenig History-Samples: {snap_state['histLen']} < 140"

    validator(snap_state, status)

    out = img_dir / filename
    tmp = img_dir / f".{filename}.tmp.png"
    tmp.unlink(missing_ok=True)
    try:
        page.screenshot(path=str(tmp), full_page=False)
        data = tmp.read_bytes()
        assert data[:8] == b"\x89PNG\r\n\x1a\n", "Keine gültige PNG-Datei erzeugt."
        w = int.from_bytes(data[16:20], "big")
        h = int.from_bytes(data[20:24], "big")
        assert (w, h) == (1920, 960), f"Unerwartete Auflösung: {w}x{h} != 1920x960"
        assert len(data) > 50_000, f"Screenshot verdächtig klein ({len(data)} Bytes)"
        tmp.chmod(0o644)
        tmp.replace(out)
        print(f"OK: {out.relative_to(proj_dir)} ({w}x{h}, {len(data)} B, HW={expected_hw}, SW=v{expected_sw})")
    finally:
        tmp.unlink(missing_ok=True)

st0 = api_get("/api/status")
assert st0.get("sw_version") == expected_sw, f"Backend SW={st0.get('sw_version')} != VERSION={expected_sw}"

with sync_playwright() as p:
    browser = p.chromium.launch(headless=True)
    context = browser.new_context(viewport={"width": 1920, "height": 960}, device_scale_factor=1)
    page = context.new_page()

    if only in ("all", "01"):
        api_post("/api/ctrl", {"mode": 0, "race_policy": 0, "soft_reset": 1, "clear_cnt": 1})
        page.goto(base_url, wait_until="domcontentloaded")
        wait_ready(page, min_history=115)
        api_post("/api/inputs", {"s": 1, "r": 0})
        time.sleep(0.45)
        api_post("/api/inputs", {"s": 0, "r": 0})
        wait_ready(page, min_history=140)
        def check_01(s, st):
            assert st.get("q") == 1, f"Erwartet NOR Q=1, ist Q={st.get('q')}"
        freeze_and_save(page, "01_nor_overview.png", check_01)

    if only in ("all", "02"):
        api_post("/api/ctrl", {"mode": 2, "race_policy": 0, "soft_reset": 1, "clear_cnt": 1})
        page.goto(base_url, wait_until="domcontentloaded")
        wait_ready(page, min_history=115)
        api_post("/api/inputs", {"s": 1, "r": 1, "en": 1})
        time.sleep(0.48)
        api_post("/api/inputs", {"en": 0})
        time.sleep(0.45)
        api_post("/api/inputs", {"s": 0, "r": 0})
        wait_ready(page, min_history=140)
        def check_02(s, st):
            assert st.get("mode") == 2, f"Erwartet GATED (2), ist {st.get('mode')}"
            assert st.get("race_cnt", 0) >= 1, "Kein Gated-Race gezählt"
        freeze_and_save(page, "02_gated_sr_race.png", check_02)

    if only in ("all", "03"):
        api_post("/api/ctrl", {"mode": 0, "race_policy": 0, "soft_reset": 1, "clear_cnt": 1})
        page.goto(base_url, wait_until="domcontentloaded")
        wait_ready(page, min_history=60)

        # 1. Moduswechsel: NOR (0) -> NAND (1) -> GATED (2) -> NOR (0)
        api_post("/api/ctrl", {"mode": 1}); time.sleep(0.50)
        api_post("/api/ctrl", {"mode": 2}); time.sleep(0.50)
        api_post("/api/ctrl", {"mode": 0}); time.sleep(0.50)

        # 2. NOR sim_release-Race
        api_post("/api/inputs", {"s": 1, "r": 1}); time.sleep(0.50)
        api_post("/api/ctrl", {"sim_release": 1}); time.sleep(0.55)

        # 3. Modus GATED (2) + Gated-Race (EN 1->0 + s=0, r=0 Cleanup)
        api_post("/api/ctrl", {"mode": 2}); time.sleep(0.50)
        api_post("/api/inputs", {"s": 1, "r": 1, "en": 1}); time.sleep(0.50)
        api_post("/api/inputs", {"en": 0}); time.sleep(0.45)
        api_post("/api/inputs", {"s": 0, "r": 0}); time.sleep(0.45)

        # 4. Prell-Demo S und Prell-Demo R
        api_post("/api/inputs", {"bounce_target": 0})
        api_post("/api/ctrl", {"bounce_trig": 1})
        wait_bounce_done()
        time.sleep(0.45)

        api_post("/api/inputs", {"bounce_target": 1})
        api_post("/api/ctrl", {"bounce_trig": 1})
        wait_bounce_done()
        time.sleep(0.45)

        wait_ready(page, min_history=140)

        def check_03(s, st):
            modes = s["modes"]
            transitions = sum(1 for i in range(1, len(modes)) if modes[i] != modes[i - 1])
            assert transitions >= 3, f"Zu wenige Moduswechsel in History: {transitions} < 3 ({modes})"
            assert st.get("race_cnt", 0) >= 2, f"Erwartet >= 2 Races (NOR + Gated), gezählt: {st.get('race_cnt')}"
            print(f"   Self-Check OK: history={s['histLen']}, mode_transitions={transitions}, race_cnt={st.get('race_cnt')}")

        freeze_and_save(page, "03_waveform_mode_markers.png", check_03)

    browser.close()

api_post("/api/ctrl", {"mode": 0, "race_policy": 0, "soft_reset": 1})
PY
