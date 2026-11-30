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
dpkg -s libnspr4 libnss3 libgbm1 >/dev/null 2>&1 || sudo "$PW_VENV/bin/python" -m playwright install-deps chromium

if [[ "$MOCK" -eq 1 ]]; then
    python3 "$PROJ_DIR/sw/sr_latch_web.py" --mock >/tmp/sr_latch_mock.log 2>&1 &
    MOCK_PID=$!
    for _ in $(seq 1 40); do
        python3 -c "import urllib.request; urllib.request.urlopen('$URL/api/status', timeout=0.5)" >/dev/null 2>&1 && break
        sleep 0.1
    done
fi

export PROJ_DIR SCREENSHOT_URL="$URL" SCREENSHOT_MOCK="$MOCK" SCREENSHOT_ONLY="$ONLY"
"$PW_VENV/bin/python" - <<'PY'
import datetime, json, os, time, urllib.request
from pathlib import Path
from playwright.sync_api import sync_playwright

proj_dir = Path(os.environ["PROJ_DIR"])
base_url = os.environ["SCREENSHOT_URL"].rstrip("/")
source_mode = "mock" if os.environ["SCREENSHOT_MOCK"] == "1" else "live"
only = os.environ["SCREENSHOT_ONLY"]
img_dir = proj_dir / "docs" / "images"
img_dir.mkdir(parents=True, exist_ok=True)
records = {}

ver_cfg = {k.strip(): v.strip() for l in (proj_dir / "VERSION").read_text().splitlines() if "=" in l and not l.strip().startswith("#") for k, v in [l.split("=", 1)]}
expected_sw = f"{ver_cfg['SW_MAJOR']}.{ver_cfg['SW_MINOR']}.{ver_cfg['SW_PATCH']}"
expected_hw = f"0x{(int(ver_cfg['HW_PROJ'],16)<<24)|(int(ver_cfg['HW_MAJOR'],16)<<16)|int(ver_cfg['HW_PATCH'],16):08X}"
READ_UI_JS = """() => {
    const st = (typeof state !== 'undefined') ? state : window.state;
    const direct = document.querySelector('#hw-badge, #hw-ver, #ver-hw, #badge-hw');
    const byText = [...document.querySelectorAll('header *, .topbar *, nav *, .badge, span, div')]
        .find(el => el.children.length === 0 && /^HW\\s+/i.test(el.textContent.trim()));
    const hwEl = direct || byText;
    const hist = (st && Array.isArray(st.history)) ? st.history : [];
    return {
        hwText: hwEl ? hwEl.textContent.trim() : '',
        modes: hist.map(h => h.mode),
        qs: hist.map(h => h.q),
        history: hist.map(h => ({ mode: h.mode, q: h.q, en_eff: (h.en_eff !== undefined ? h.en_eff : (h.en !== undefined ? h.en : 0)) })),
        histLen: hist.length
    };
}"""

def api_get(path):
    with urllib.request.urlopen(f"{base_url}{path}", timeout=2.5) as r:
        return json.loads(r.read().decode("utf-8"))

def api_post(path, body):
    req = urllib.request.Request(f"{base_url}{path}", data=json.dumps(body).encode("utf-8"), headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=2.5) as r:
        return json.loads(r.read().decode("utf-8"))

def wait_bounce_done(timeout_s=3.5):
    deadline = time.monotonic() + timeout_s
    while time.monotonic() < deadline:
        if api_get("/api/status").get("bounce_active", 0) == 0:
            return
        time.sleep(0.08)
    raise AssertionError("Prell-Burst (bounce_active) wurde nicht innerhalb von 3.5 s beendet.")

def wait_ready(page, min_history=140, timeout_s=48.0):
    deadline, info = time.monotonic() + timeout_s, {}
    while time.monotonic() < deadline:
        info = page.evaluate(READ_UI_JS)
        if info["hwText"] and "HW -" not in info["hwText"] and "0x" in info["hwText"] and info["histLen"] >= min_history:
            page.evaluate("() => new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)))")
            return info
        time.sleep(0.12)
    raise AssertionError(f"Timeout beim Warten auf Live-Daten (erwartet min_history={min_history}, aktuell={info}).")

def freeze_and_save(page, filename, validator):
    btn = page.locator("#btn-freeze, #freeze-btn, button:has-text('Hold Freeze'), button:has-text('Freeze')").first
    assert btn.count() >= 1, "Hold-Freeze-Button wurde im DOM nicht gefunden."
    if btn.is_visible():
        btn.click()
    else:
        page.evaluate("() => { if (typeof state !== 'undefined') state.frozen = true; }")
    page.wait_for_timeout(180)
    page.evaluate("() => new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)))")

    snap = page.evaluate(READ_UI_JS)
    st = api_get("/api/status")
    assert st.get("sw_version") == expected_sw, (
        f"SW-Version Mismatch: Backend={st.get('sw_version')!r} != VERSION={expected_sw!r}"
    )
    assert snap["hwText"], "HW-Badge im DOM ist leer (#hw-badge nicht gerendert)."
    assert "HW -" not in snap["hwText"], f"HW-Badge zeigt noch Platzhalter: {snap['hwText']!r}"
    assert expected_hw.lower() in snap["hwText"].lower(), (
        f"HW-Badge Mismatch: UI={snap['hwText']!r} != erwartet {expected_hw}"
    )
    assert snap["histLen"] >= 140, f"Zu wenige History-Samples in Waveform: {snap['histLen']} < 140"

    check_summary = validator(snap, st)

    out, tmp = img_dir / filename, img_dir / f".{filename}.tmp.png"
    tmp.unlink(missing_ok=True)
    try:
        page.screenshot(path=str(tmp), full_page=False)
        data = tmp.read_bytes()
        assert data[:8] == b"\x89PNG\r\n\x1a\n", f"{filename}: Ungueltiger PNG-Header."
        w, h = int.from_bytes(data[16:20], "big"), int.from_bytes(data[20:24], "big")
        assert (w, h) == (1920, 960), f"{filename}: Unerwartete Aufloesung {w}x{h} != 1920x960."
        assert len(data) > 50_000, f"{filename}: Datei verdaechtig klein ({len(data)} Bytes < 50000)."
        tmp.chmod(0o644)
        tmp.replace(out)
        ts_now = datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S")
        records[filename] = (
            f"| `{filename}` | `{source_mode}` (`{base_url}`) | {ts_now} (Build `{st.get('build_ts', '-')}`) "
            f"| `{expected_hw}` / `v{expected_sw}` | {w}×{h} ({len(data):,} B) | {check_summary} |"
        )
        print(f"OK: {out.relative_to(proj_dir)} ({w}x{h}, {len(data)} B, HW={expected_hw}, SW=v{expected_sw})")
    finally:
        tmp.unlink(missing_ok=True)
st_init = api_get("/api/status")
assert st_init.get("sw_version") == expected_sw, (
    f"Initialer SW-Check fehlgeschlagen: API={st_init.get('sw_version')!r} != VERSION={expected_sw!r}"
)

with sync_playwright() as p:
    browser = p.chromium.launch(headless=True)
    page = browser.new_context(viewport={"width": 1920, "height": 960}, device_scale_factor=1).new_page()

    if only in ("all", "01"):
        api_post("/api/ctrl", {"mode": 0, "race_policy": 0, "soft_reset": 1, "clear_cnt": 1})
        page.goto(base_url, wait_until="domcontentloaded")
        wait_ready(page, 115)
        api_post("/api/inputs", {"s": 1, "r": 0})
        time.sleep(0.45)
        api_post("/api/inputs", {"s": 0, "r": 0})
        wait_ready(page, 140)
        def check_01(s, st):
            assert st.get("mode") == 0, f"Bild 01: Erwartet NOR-Modus (0), ist {st.get('mode')}"
            assert st.get("q") == 1, f"Bild 01: Erwartet gesetzten Ausgang Q=1, ist Q={st.get('q')}"
            return f"history={s['histLen']}, mode=NOR, Q=1 (HOLD)"
        freeze_and_save(page, "01_nor_overview.png", check_01)

    if only in ("all", "02"):
        api_post("/api/ctrl", {"mode": 2, "race_policy": 0, "soft_reset": 1, "clear_cnt": 1})
        page.goto(base_url, wait_until="domcontentloaded")
        wait_ready(page, 115)
        api_post("/api/inputs", {"s": 1, "r": 1, "en": 1})
        time.sleep(0.48)
        api_post("/api/inputs", {"en": 0})
        time.sleep(0.45)
        api_post("/api/inputs", {"s": 0, "r": 0})
        wait_ready(page, 140)
        def check_02(s, st):
            assert st.get("mode") == 2, f"Bild 02: Erwartet GATED-Modus (2), ist {st.get('mode')}"
            assert st.get("race_cnt", 0) >= 1, f"Bild 02: Kein Gated-Race gezaehlt (race_cnt={st.get('race_cnt')})"
            return f"history={s['histLen']}, mode=GATED, race_cnt={st.get('race_cnt')}"
        freeze_and_save(page, "02_gated_sr_race.png", check_02)

    if only in ("all", "03"):
        api_post("/api/ctrl", {"mode": 0, "race_policy": 0, "soft_reset": 1, "clear_cnt": 1})
        page.goto(base_url, wait_until="domcontentloaded")
        wait_ready(page, 20)
        for m in (1, 2, 0):
            api_post("/api/ctrl", {"mode": m})
            time.sleep(1.85)
        api_post("/api/inputs", {"s": 1, "r": 1})
        time.sleep(0.80)
        api_post("/api/ctrl", {"sim_release": 1})
        time.sleep(0.85)
        api_post("/api/ctrl", {"mode": 2})
        time.sleep(1.85)
        api_post("/api/inputs", {"s": 1, "r": 1, "en": 1})
        time.sleep(0.80)
        api_post("/api/inputs", {"en": 0})
        time.sleep(0.80)
        api_post("/api/inputs", {"s": 0, "r": 0})
        time.sleep(0.80)
        api_post("/api/ctrl", {"mode": 0})
        time.sleep(1.85)
        for tgt, exp_q in ((0, 1), (1, 0)):
            api_post("/api/inputs", {"bounce_target": tgt})
            api_post("/api/ctrl", {"bounce_trig": 1})
            wait_bounce_done()
            q_now = api_get("/api/status").get("q")
            assert q_now == exp_q, f"Bild 03: Prell-Demo bounce_target={tgt} ergab Q={q_now}, erwartet Q={exp_q}"
            time.sleep(0.55)
        wait_ready(page, 140)
        def check_03(s, st):
            modes, qs = s["modes"], s["qs"]
            t_idx = [i for i in range(1, len(modes)) if modes[i] != modes[i - 1]]
            assert len(t_idx) >= 5, f"Bild 03: Zu wenige Moduswechsel in History ({len(t_idx)} < 5)"
            min_gap = min(b - a for a, b in zip(t_idx, t_idx[1:]))
            assert min_gap >= 7, f"Bild 03: Moduswechsel zu dicht beieinander (min_gap={min_gap} < 7 Samples)"
            assert st.get("race_cnt", 0) >= 2, f"Bild 03: Erwartet >= 2 Races (NOR + Gated), ist {st.get('race_cnt')}"
            tail_q = qs[t_idx[-1]:]
            has_rise = any(tail_q[i - 1] == 0 and tail_q[i] == 1 for i in range(1, len(tail_q)))
            has_fall = any(tail_q[i - 1] == 1 and tail_q[i] == 0 for i in range(1, len(tail_q)))
            assert has_rise and has_fall, f"Bild 03: Kein vollstaendiger Q-Uebergang 0->1->0 im NOR-Prellabschnitt: {tail_q}"
            summary = f"history={s['histLen']}, transitions={len(t_idx)}, min_gap={min_gap}, races={st.get('race_cnt')}, bounce_Q=0->1->0"
            print(f"   Self-Check OK: {summary}")
            return summary
        freeze_and_save(page, "03_waveform_mode_markers.png", check_03)


        # Bild 04: D-Latch Modus (mode=3) + Prell-Demo auf D
        api_post("/api/ctrl", {"mode": 3, "clear_cnt": 1, "clear_events": 1, "soft_reset": 1})
        api_post("/api/ctrl", {"mode": 3, "clear_cnt": 1, "clear_events": 1})
        page.reload(wait_until="domcontentloaded")
        api_post("/api/inputs", {"d": 0, "en": 1})
        wait_ready(page, 20)
        api_post("/api/inputs", {"d": 1, "en": 1})
        time.sleep(1.8)
        api_post("/api/inputs", {"d": 0, "en": 1})
        time.sleep(1.8)
        api_post("/api/inputs", {"d": 1, "en": 1})
        time.sleep(1.8)
        api_post("/api/inputs", {"bounce_target": 0})
        api_post("/api/ctrl", {"bounce_trig": 1})
        wait_bounce_done()
        time.sleep(1.8)
        api_post("/api/inputs", {"d": 0, "en": 0})
        wait_ready(page, 140)
        time.sleep(0.35)
        wait_ready(page, 25)
        def check_04(s, st):
            assert st.get("mode") == 3, f"Bild 04: Erwartet mode=3 (DLATCH), ist {st.get('mode')}"
            assert st.get("last_op_name") == "LOCKED", f"Bild 04: Erwartet LOCKED bei EN=0, ist {st.get('last_op_name')}"
            hist = s.get("history", [])
            qs = [h["q"] for h in hist if h.get("mode") == 3 and h.get("en_eff", h.get("en")) == 1]
            q_flips = sum(1 for i in range(1, len(qs)) if qs[i] != qs[i - 1])
            assert q_flips >= 2, f"Bild 04: Erwartet >= 2 Q-Wechsel bei mode=3 & EN=1, ist {q_flips} (qs={qs})"
            return f"mode=DLATCH(3), q={st.get('q')}, dlatch_en1_flips={q_flips}, op={st.get('last_op_name')}, chg={st.get('change_cnt')}"
        freeze_and_save(page, "04_dlatch_bounce.png", check_04)
        if page.locator("#btn-freeze").count():
            page.locator("#btn-freeze").click()

        # Bild 05: Ereignis-Ansicht (Tab Ereignisse) + FIFO-Eintraege
        for _ in range(4):
            api_post("/api/inputs", {"d": 1, "en": 1})
            time.sleep(0.06)
            api_post("/api/inputs", {"d": 0, "en": 1})
            time.sleep(0.06)
        api_post("/api/inputs", {"en": 0})
        time.sleep(0.35)
        if page.locator("#tab-events").count():
            page.locator("#tab-events").click()
        time.sleep(0.5)
        def check_05(s, st):
            ev_resp = api_get("/api/events?since=0&limit=500")
            evs = ev_resp.get("events", [])
            assert len(evs) >= 4, f"Bild 05: Erwartet >= 4 Ereignisse, erhalten {len(evs)}"
            return f"events={len(evs)}, overflow={ev_resp.get('overflow', 0)}, dropped={ev_resp.get('dropped', 0)}"
        freeze_and_save(page, "05_event_log.png", check_05)
        if page.locator("#tab-sample").count():
            page.locator("#tab-sample").click()
        if page.locator("#btn-freeze").count():
            page.locator("#btn-freeze").click()

    browser.close()

readme_path = img_dir / "README.md"
existing = {}
if readme_path.is_file():
    for line in readme_path.read_text(encoding="utf-8").splitlines():
        if line.startswith("| `") and line.endswith("|"):
            fname = line.split("`")[1]
            existing[fname] = line
existing.update(records)
lines = [
    "# Dashboard-Screenshots (`17_sr_latch`)",
    "",
    "Automatisch erzeugt und verifiziert durch `./scripts/make_screenshots.sh`.",
    "",
    "| Datei | Quelle | Zeitpunkt | HW / SW | Auflösung & Größe | Ergebnis der Selbstprüfung |",
    "| :--- | :--- | :--- | :--- | :--- | :--- |",
]
for fname in ("01_nor_overview.png", "02_gated_sr_race.png", "03_waveform_mode_markers.png", "04_dlatch_bounce.png", "05_event_log.png"):
    if fname in existing:
        lines.append(existing[fname])
readme_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
print(f"OK: {readme_path.relative_to(proj_dir)} aktualisiert")

api_post("/api/ctrl", {"mode": 0, "race_policy": 0, "soft_reset": 1})
PY
