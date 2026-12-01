#!/usr/bin/env bash
set -euo pipefail

COMMON_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJ_DIR=""
HOOK_PY=""
MODE="--mock"
CUSTOM_URL=""
ONLY="all"

usage() {
    cat <<'USAGE'
Usage: ./common/scripts/make_screenshots_common.sh PROJ_DIR HOOK_PY [--mock | --live | --url URL] [--only ID|all]

Optionen:
  --mock      Startet den lokalen Mock-Server (Standard: http://127.0.0.1:18080, sofern nicht via --url/Hook gesetzt)
  --live      Verwendet das Board unter LIVE_URL (Standard: http://192.168.50.2:8080)
  --url URL   Verwendet eine explizite Basis-URL
  --only SPEC Filtert auf bestimmte Bild-IDs (z. B. "01", "01,03" oder "all")
  -h, --help  Zeigt diese Hilfe an

Hinweis: --live / --url kann am Laufende einen soft_reset / clear_cnt auf dem Board ausführen.
USAGE
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        -h|--help)
            usage
            exit 0
            ;;
        --mock)
            MODE="--mock"
            CUSTOM_URL=""
            shift
            ;;
        --live)
            MODE="--live"
            shift
            ;;
        --url)
            [[ $# -ge 2 ]] || { echo "FEHLER: --url benötigt ein Argument" >&2; exit 2; }
            CUSTOM_URL="$2"
            MODE="--url"
            shift 2
            ;;
        --only)
            [[ $# -ge 2 ]] || { echo "FEHLER: --only benötigt ein Argument" >&2; exit 2; }
            ONLY="$2"
            shift 2
            ;;
        -*)
            echo "FEHLER: Unbekannte Option: $1" >&2
            exit 2
            ;;
        *)
            if [[ -z "$PROJ_DIR" ]]; then
                PROJ_DIR="$1"
            elif [[ -z "$HOOK_PY" ]]; then
                HOOK_PY="$1"
            else
                echo "FEHLER: Unerwartetes Positionsargument: $1" >&2
                exit 2
            fi
            shift
            ;;
    esac
done

[[ -n "$PROJ_DIR" && -d "$PROJ_DIR" ]] || { echo "FEHLER: PROJ_DIR fehlt oder ist kein Verzeichnis" >&2; exit 1; }
[[ -n "$HOOK_PY" && -f "$HOOK_PY" ]]   || { echo "FEHLER: HOOK_PY fehlt oder ist keine Datei" >&2; exit 1; }

PYTHONPATH="$COMMON_DIR/py" python3 - "$PROJ_DIR" "$HOOK_PY" "$MODE" "$CUSTOM_URL" "$ONLY" <<'PRE_PY'
import importlib.util
import socket
import sys
import urllib.parse
from pathlib import Path
from web_base import load_version_info

proj_dir = Path(sys.argv[1]).resolve()
hook_py = Path(sys.argv[2]).resolve()
mode_arg, custom_url_s, only_arg = sys.argv[3:6]

load_version_info(proj_dir / "VERSION")

spec = importlib.util.spec_from_file_location("proj_screenshot_hook_pre", str(hook_py))
hook = importlib.util.module_from_spec(spec)
assert spec.loader is not None
spec.loader.exec_module(hook)

assert callable(getattr(hook, "run_shots", None)), "Hook muss callable run_shots(page, ctx) bereitstellen"
read_ui_js = getattr(hook, "READ_UI_JS", None)
assert isinstance(read_ui_js, str) and read_ui_js.strip(), "Hook muss nicht-leeres READ_UI_JS bereitstellen"

hook_shot_ids = getattr(hook, "SHOT_IDS", None)
if hook_shot_ids is not None:
    known_ids = {str(x).strip() for x in hook_shot_ids}
    only_tokens = {t.strip() for t in only_arg.split(",") if t.strip()}
    if only_tokens and "all" not in only_tokens:
        unknown = sorted(only_tokens - known_ids)
        assert not unknown, f"Unbekannte --only ID(s): {', '.join(unknown)}"

if mode_arg == "--mock":
    if custom_url_s:
        base_url = custom_url_s.rstrip("/")
    else:
        base_url = str(getattr(hook, "MOCK_URL", "http://127.0.0.1:18080")).rstrip("/")
    parsed = urllib.parse.urlparse(base_url)
    host = parsed.hostname or "127.0.0.1"
    port = parsed.port or 18080
    family = socket.AF_INET6 if ":" in host else socket.AF_INET
    with socket.socket(family, socket.SOCK_STREAM) as s:
        s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        try:
            s.bind((host, port))
        except OSError as exc:
            raise AssertionError(f"Port {host}:{port} ist bereits belegt ({exc})") from exc
PRE_PY

PW_VENV="${PW_VENV:-$HOME/.venvs/playwright}"
if [[ ! -x "$PW_VENV/bin/python" ]] || ! "$PW_VENV/bin/python" -c "import playwright" >/dev/null 2>&1; then
    echo "Richte Playwright-venv unter $PW_VENV ein ..."
    mkdir -p "$(dirname "$PW_VENV")"
    python3 -m venv "$PW_VENV" || { echo "FEHLER: python3-venv fehlt" >&2; exit 1; }
    "$PW_VENV/bin/python" -m pip install -q --upgrade pip playwright
    "$PW_VENV/bin/python" -m playwright install chromium
fi
dpkg -s libnspr4 libnss3 libgbm1 >/dev/null 2>&1 || sudo "$PW_VENV/bin/python" -m playwright install-deps chromium

"$PW_VENV/bin/python" - "$COMMON_DIR/py" "$PROJ_DIR" "$HOOK_PY" "$MODE" "$CUSTOM_URL" "$ONLY" <<'PY'
import datetime
import importlib.util
import json
import os
import re
import signal
import socket
import subprocess
import sys
import time
import urllib.parse
import urllib.request
from pathlib import Path
from playwright.sync_api import sync_playwright

common_py, proj_dir_s, hook_py_s, mode_arg, custom_url_s, only_arg = sys.argv[1:7]
sys.path.insert(0, common_py)

from web_base import load_version_info  # noqa: E402

proj_dir = Path(proj_dir_s).resolve()
hook_py = Path(hook_py_s).resolve()
is_live = (mode_arg in ("--live", "--url"))

ver_info = load_version_info(proj_dir / "VERSION")
expected_hw = ver_info["hw_version_expected"]
expected_sw = ver_info["sw_version"]

spec = importlib.util.spec_from_file_location("proj_screenshot_hook", str(hook_py))
hook = importlib.util.module_from_spec(spec)
assert spec.loader is not None
spec.loader.exec_module(hook)

assert callable(getattr(hook, "run_shots", None)), "Hook muss callable run_shots(page, ctx) bereitstellen"
read_ui_js = getattr(hook, "READ_UI_JS", None)
assert isinstance(read_ui_js, str) and read_ui_js.strip(), "Hook muss nicht-leeres READ_UI_JS bereitstellen"

if custom_url_s:
    base_url = custom_url_s.rstrip("/")
elif mode_arg == "--live":
    base_url = getattr(hook, "LIVE_URL", "http://192.168.50.2:8080").rstrip("/")
else:
    base_url = getattr(hook, "MOCK_URL", "http://127.0.0.1:18080").rstrip("/")

default_min_history = int(getattr(hook, "DEFAULT_MIN_HISTORY", 140))
img_dir = proj_dir / "docs/images"
img_dir.mkdir(parents=True, exist_ok=True)
readme_path = img_dir / "README.md"

hook_shot_ids = getattr(hook, "SHOT_IDS", None)
known_shot_ids = {str(x).strip() for x in hook_shot_ids} if hook_shot_ids is not None else set()
only_tokens = {t.strip() for t in only_arg.split(",") if t.strip()}
only_all = ("all" in only_tokens) or (len(only_tokens) == 0)
if not only_all and known_shot_ids:
    unknown_ids = sorted(only_tokens - known_shot_ids)
    assert not unknown_ids, f"Unbekannte --only ID(s): {', '.join(unknown_ids)} (erlaubt: {', '.join(sorted(known_shot_ids))})"

produced_shots: set[str] = set()
produced_files: set[str] = set()


def want_shot(shot_id: str) -> bool:
    if known_shot_ids:
        assert shot_id in known_shot_ids, f"Unbekannte Shot-ID im Hook: {shot_id!r}"
    return only_all or (shot_id in only_tokens)


def load_existing_rows(md_path: Path) -> dict[str, str]:
    rows: dict[str, str] = {}
    if not md_path.exists():
        return rows
    for line in md_path.read_text(encoding="utf-8").splitlines():
        m = re.match(r"^\|\s*`([^`]+)`\s*\|.*\|$", line.strip())
        if m:
            rows[m.group(1)] = line.strip()
    return rows


def sort_key_filename(fname: str) -> tuple[int, str]:
    m = re.match(r"^(\d+)", fname)
    num = int(m.group(1), 10) if m else 10**9
    return (num, fname)


def write_readme(rows_map: dict[str, str]) -> None:
    out_lines = [
        f"# Dashboard-Screenshots (`{proj_dir.name}`)",
        "",
        "Automatisch erzeugt und verifiziert über `common/scripts/make_screenshots_common.sh`.",
        "",
        "| Datei | Quelle | Zeitpunkt | HW / SW | Auflösung & Größe | Ergebnis der Selbstprüfung |",
        "| :--- | :--- | :--- | :--- | :--- | :--- |",
    ]
    for fname in sorted(rows_map.keys(), key=sort_key_filename):
        if (img_dir / fname).is_file():
            out_lines.append(rows_map[fname])
    readme_path.write_text("\n".join(out_lines) + "\n", encoding="utf-8")


records: dict[str, str] = load_existing_rows(readme_path)
mock_proc: subprocess.Popen | None = None
mock_log_fh = None

def _on_term_signal(signum, _frame):
    raise SystemExit(128 + int(signum))


signal.signal(signal.SIGTERM, _on_term_signal)
signal.signal(signal.SIGHUP, _on_term_signal)


def assert_port_free(host: str, port: int) -> None:
    family = socket.AF_INET6 if ":" in host else socket.AF_INET
    with socket.socket(family, socket.SOCK_STREAM) as s:
        s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        try:
            s.bind((host, port))
        except OSError as exc:
            raise AssertionError(f"Port {host}:{port} ist bereits belegt ({exc})") from exc


mock_log_path: Path | None = None

if mode_arg == "--mock":
    parsed = urllib.parse.urlparse(base_url)
    host = parsed.hostname or "127.0.0.1"
    port = parsed.port or 18080
    assert_port_free(host, port)
    raw_mock_cmd = getattr(hook, "MOCK_CMD", None)
    if raw_mock_cmd is None:
        candidates = sorted((proj_dir / "sw").glob("*_web.py"))
        assert candidates, f"Kein *_web.py unter {proj_dir / 'sw'} für --mock gefunden"
        mock_cmd = [sys.executable, str(candidates[0]), "--mock", "--host", host, "--port", str(port)]
    else:
        fmt_ctx = {"proj": str(proj_dir), "proj_dir": str(proj_dir), "host": host, "port": str(port)}
        mock_cmd = [
            part.format(**fmt_ctx) if isinstance(part, str) else str(part)
            for part in raw_mock_cmd
        ]
    mock_log_path = Path(f"/tmp/common_mock_{proj_dir.name}_{port}.log")
    mock_log_fh = mock_log_path.open("w", encoding="utf-8")
    mock_proc = subprocess.Popen(
        list(mock_cmd),
        stdout=mock_log_fh,
        stderr=subprocess.STDOUT,
        preexec_fn=os.setsid,
    )


def cleanup_mock() -> None:
    global mock_proc, mock_log_fh
    if mock_proc is not None:
        try:
            if mock_proc.poll() is None:
                os.killpg(os.getpgid(mock_proc.pid), signal.SIGTERM)
                mock_proc.wait(timeout=3.0)
        except Exception:
            try:
                if mock_proc.poll() is None:
                    os.killpg(os.getpgid(mock_proc.pid), signal.SIGKILL)
            except Exception:
                pass
        mock_proc = None
    if mock_log_fh is not None:
        try:
            mock_log_fh.close()
        except Exception:
            pass
        mock_log_fh = None


def api_get(path: str) -> dict:
    with urllib.request.urlopen(base_url + path, timeout=5) as r:
        return json.loads(r.read().decode("utf-8"))


def api_post(path: str, payload: dict) -> dict:
    data = json.dumps(payload).encode("utf-8")
    req = urllib.request.Request(
        base_url + path,
        data=data,
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=5) as r:
        return json.loads(r.read().decode("utf-8"))


def _tail_mock_log(lines_n: int = 20) -> str:
    if mock_log_path is None or not mock_log_path.exists():
        return ""
    lines = mock_log_path.read_text(encoding="utf-8", errors="replace").splitlines()
    return "\n".join(lines[-lines_n:])


def wait_for_server(timeout_s: float = 8.0) -> None:
    deadline = time.monotonic() + timeout_s
    last_err: Exception | None = None
    while time.monotonic() < deadline:
        if mock_proc is not None and mock_proc.poll() is not None:
            rc = mock_proc.returncode
            tail = _tail_mock_log()
            raise AssertionError(f"Mock-Prozess vorzeitig beendet (rc={rc})\n--- Mock-Log ---\n{tail}")
        try:
            st = api_get("/api/status")
            if isinstance(st, dict):
                return
        except Exception as exc:
            last_err = exc
        time.sleep(0.1)
    tail = _tail_mock_log()
    extra = f"\n--- Mock-Log ---\n{tail}" if tail else ""
    raise AssertionError(f"Server unter {base_url} nicht rechtzeitig bereit ({last_err}){extra}")


def wait_ready(page, min_history: int | None = None, timeout_s: float = 48.0) -> dict:
    req_hist = default_min_history if min_history is None else int(min_history)
    deadline = time.monotonic() + timeout_s
    last: dict = {}
    while time.monotonic() < deadline:
        res = page.evaluate(read_ui_js)
        last = res if isinstance(res, dict) else {}
        hw_txt = str(last.get("hwText", "") or "").strip()
        hist_len = int(last.get("histLen", 0) or 0)
        if hw_txt and ("HW -" not in hw_txt) and ("0x" in hw_txt) and hist_len >= req_hist:
            page.evaluate("() => new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)))")
            return last
        time.sleep(0.12)
    raise AssertionError(f"Timeout beim Warten auf Live-Daten (min_history={req_hist}, last={last})")


def freeze_and_save(page, filename: str, validator, min_history: int | None = None, shot_id: str | None = None, require_freeze: bool = True) -> None:
    req_hist = default_min_history if min_history is None else int(min_history)
    btn = page.locator("#btn-freeze, #freeze-btn, button:has-text('Hold Freeze'), button:has-text('Freeze')").first
    if require_freeze:
        assert btn.count() >= 1, "Freeze-Button wurde im DOM nicht gefunden"
        assert btn.is_visible(), "Freeze-Button ist nicht sichtbar"
        btn.click()
    page.wait_for_timeout(180)
    page.evaluate("() => new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)))")
    frozen_val = page.evaluate(
        """() => {
            const st = (typeof state !== 'undefined') ? state : window.state;
            if (!st || !('frozen' in st)) return null;
            return st.frozen;
        }"""
    )
    if frozen_val is not None:
        assert bool(frozen_val) is True, f"Erwartet state.frozen == True beim Screenshot, ist {frozen_val!r}"

    snap = page.evaluate(read_ui_js)
    assert isinstance(snap, dict), "READ_UI_JS muss ein Objekt liefern"
    st = api_get("/api/status")
    assert st.get("sw_version") == expected_sw, f"SW mismatch: {st.get('sw_version')!r} != {expected_sw!r}"
    hw_txt = str(snap.get("hwText", "") or "")
    assert expected_hw.lower() in hw_txt.lower(), f"HW badge mismatch: {hw_txt!r} != {expected_hw}"
    hist_len = int(snap.get("histLen", 0) or 0)
    assert hist_len >= req_hist, f"Too few samples: {hist_len} < {req_hist}"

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
        produced_files.add(filename)
        if shot_id is not None:
            produced_shots.add(str(shot_id).strip())
        ts_now = datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S")
        src_label = "url" if mode_arg == "--url" else ("live" if is_live else "mock")
        records[filename] = (
            f"| `{filename}` | `{src_label}` (`{base_url}`) | {ts_now} (Build `{st.get('build_ts', '-')}`) "
            f"| `{expected_hw}` / `v{expected_sw}` | {w}×{h} ({len(data):,} B) | {summary} |"
        )
        print(f"OK: {out.relative_to(proj_dir)} ({w}x{h}, {len(data)} B, HW={expected_hw}, SW=v{expected_sw})")
    finally:
        tmp.unlink(missing_ok=True)


ctx: dict | None = None
try:
    wait_for_server()
    st_init = api_get("/api/status")
    assert st_init.get("sw_version") == expected_sw, f"Initial SW mismatch: {st_init.get('sw_version')!r} != {expected_sw!r}"

    ctx = {
        "proj_dir": proj_dir,
        "base_url": base_url,
        "is_live": is_live,
        "only": only_arg,
        "only_tokens": only_tokens,
        "want_shot": want_shot,
        "api_get": api_get,
        "api_post": api_post,
        "wait_ready": wait_ready,
        "freeze_and_save": freeze_and_save,
    }

    with sync_playwright() as pw:
        browser = pw.chromium.launch(headless=True)
        try:
            page = browser.new_context(viewport={"width": 1920, "height": 960}, device_scale_factor=1).new_page()
            hook.run_shots(page, ctx)
        finally:
            browser.close()

    if not only_all and known_shot_ids:
        missing_produced = [
            s for s in sorted(known_shot_ids)
            if want_shot(s) and (s not in produced_shots) and not any(fn.startswith(f"{s}_") for fn in produced_files)
        ]
        for s_id in missing_produced:
            print(f"Warnung: --only enthielt '{s_id}', es wurde aber kein Screenshot erzeugt.", file=sys.stderr)
finally:
    if is_live and ctx is not None and callable(getattr(hook, "teardown", None)):
        try:
            hook.teardown(ctx)
        except Exception as exc:
            print(f"Hinweis: Hook-teardown fehlgeschlagen: {exc}", file=sys.stderr)
    try:
        if records or readme_path.exists():
            write_readme(records)
            print("OK: docs/images/README.md aktualisiert")
    finally:
        cleanup_mock()
PY
