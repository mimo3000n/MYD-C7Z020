#!/usr/bin/env bash
set -euo pipefail

COMMON_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJ_DIR="${1:-}"
HOOK_PY="${2:-}"
MODE="${3:---mock}"

[[ -d "$PROJ_DIR" ]] || { echo "FEHLER: PROJ_DIR fehlt" >&2; exit 1; }
[[ -f "$HOOK_PY" ]]   || { echo "FEHLER: HOOK_PY fehlt" >&2; exit 1; }

PW_VENV="${PW_VENV:-$HOME/.venvs/playwright}"
if [[ ! -x "$PW_VENV/bin/python" ]] || ! "$PW_VENV/bin/python" -c "import playwright" >/dev/null 2>&1; then
    echo "Richte Playwright-venv unter $PW_VENV ein ..."
    mkdir -p "$(dirname "$PW_VENV")"
    python3 -m venv "$PW_VENV" || { echo "FEHLER: python3-venv fehlt" >&2; exit 1; }
    "$PW_VENV/bin/python" -m pip install -q --upgrade pip playwright
    "$PW_VENV/bin/python" -m playwright install chromium
fi
dpkg -s libnspr4 libnss3 libgbm1 >/dev/null 2>&1 || sudo "$PW_VENV/bin/python" -m playwright install-deps chromium

"$PW_VENV/bin/python" - "$COMMON_DIR/py" "$PROJ_DIR" "$HOOK_PY" "$MODE" <<'PY'
import datetime
import importlib.util
import json
import sys
import time
import urllib.request
from pathlib import Path
from playwright.sync_api import sync_playwright

common_py, proj_dir_s, hook_py_s, mode_arg = sys.argv[1:5]
sys.path.insert(0, common_py)

from web_base import load_version_info  # noqa: E402

proj_dir = Path(proj_dir_s).resolve()
hook_py = Path(hook_py_s).resolve()
is_live = (mode_arg == "--live")

ver_info = load_version_info(proj_dir / "VERSION")
expected_hw = ver_info["hw_version_expected"]
expected_sw = ver_info["sw_version"]

spec = importlib.util.spec_from_file_location("proj_screenshot_hook", str(hook_py))
hook = importlib.util.module_from_spec(spec)
assert spec.loader is not None
spec.loader.exec_module(hook)

base_url = getattr(hook, "LIVE_URL", "http://192.168.50.2:8080") if is_live else getattr(hook, "MOCK_URL", "http://127.0.0.1:18080")
img_dir = proj_dir / "docs/images"
img_dir.mkdir(parents=True, exist_ok=True)
records: dict[str, str] = {}

def api_get(path: str) -> dict:
    with urllib.request.urlopen(base_url + path, timeout=5) as r:
        return json.loads(r.read().decode("utf-8"))

def api_post(path: str, payload: dict) -> dict:
    data = json.dumps(payload).encode("utf-8")
    req = urllib.request.Request(base_url + path, data=data, headers={"Content-Type": "application/json"}, method="POST")
    with urllib.request.urlopen(req, timeout=5) as r:
        return json.loads(r.read().decode("utf-8"))

def wait_ready(page, min_history: int = 140, timeout_s: float = 20.0) -> dict:
    deadline = time.monotonic() + timeout_s
    last = {}
    while time.monotonic() < deadline:
        last = page.evaluate("() => ({ histLen: (typeof state !== 'undefined' && state.hist) ? state.hist.length : 0 })")
        if last.get("histLen", 0) >= min_history:
            return last
        time.sleep(0.1)
    raise AssertionError(f"Timeout beim Warten auf Live-Daten (min_history={min_history}, last={last})")

def freeze_and_save(page, filename: str, validator) -> None:
    btn = page.locator("#btn-freeze, #freeze-btn, button:has-text('Hold Freeze'), button:has-text('Freeze')").first
    if btn.count() >= 1 and btn.is_visible():
        btn.click()
    else:
        page.evaluate("() => { if (typeof state !== 'undefined') state.frozen = true; }")
    page.wait_for_timeout(180)
    page.evaluate("() => new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)))")

    snap = page.evaluate(getattr(hook, "READ_UI_JS", "() => ({ hwText: document.body.innerText.slice(0, 80), histLen: 140 })"))
    st = api_get("/api/status")
    assert st.get("sw_version") == expected_sw, f"SW mismatch: {st.get('sw_version')!r} != {expected_sw!r}"
    assert expected_hw.lower() in snap.get("hwText", "").lower(), f"HW badge mismatch: {snap.get('hwText')!r} != {expected_hw}"
    assert snap.get("histLen", 0) >= 140, f"Too few samples: {snap.get('histLen')}"

    summary = validator(snap, st)
    out = img_dir / filename
    tmp = img_dir / f".{filename}.tmp.png"
    tmp.unlink(missing_ok=True)
    try:
        page.screenshot(path=str(tmp), full_page=False)
        data = tmp.read_bytes()
        assert data[:8] == b"\x89PNG\r\n\x1a\n", f"{filename}: invalid PNG header"
        w = int.from_bytes(data[16:20], "big")
        h = int.from_bytes(data[20:24], "big")
        assert (w, h) == (1920, 960), f"{filename}: unexpected size {w}x{h}"
        assert len(data) > 50_000, f"{filename}: PNG too small ({len(data)} B)"
        tmp.chmod(0o644)
        tmp.replace(out)
        ts_now = datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S")
        src_label = "live" if is_live else "mock"
        records[filename] = (
            f"| `{filename}` | `{src_label}` (`{base_url}`) | {ts_now} (Build `{st.get('build_ts', '-')}`) "
            f"| `{expected_hw}` / `v{expected_sw}` | {w}×{h} ({len(data):,} B) | {summary} |"
        )
        print(f"OK: {out.relative_to(proj_dir)} ({w}x{h}, {len(data)} B, HW={expected_hw}, SW=v{expected_sw})")
    finally:
        tmp.unlink(missing_ok=True)

st_init = api_get("/api/status")
assert st_init.get("sw_version") == expected_sw, f"Initial SW mismatch: {st_init.get('sw_version')!r} != {expected_sw!r}"

ctx = {
    "proj_dir": proj_dir,
    "base_url": base_url,
    "is_live": is_live,
    "api_get": api_get,
    "api_post": api_post,
    "wait_ready": wait_ready,
    "freeze_and_save": freeze_and_save,
}

with sync_playwright() as p:
    browser = p.chromium.launch(headless=True)
    page = browser.new_context(viewport={"width": 1920, "height": 960}, device_scale_factor=1).new_page()
    hook.run_shots(page, ctx)
    browser.close()

readme = img_dir / "README.md"
lines = [
    f"# Dashboard-Screenshots (`{proj_dir.name}`)",
    "",
    "Automatisch erzeugt und verifiziert über `common/scripts/make_screenshots_common.sh`.",
    "",
    "| Datei | Quelle | Zeitpunkt | HW / SW | Auflösung & Größe | Ergebnis der Selbstprüfung |",
    "| :--- | :--- | :--- | :--- | :--- | :--- |",
]
for fname in sorted(records):
    lines.append(records[fname])
readme.write_text("\n".join(lines) + "\n", encoding="utf-8")
print("OK: docs/images/README.md aktualisiert")
PY
