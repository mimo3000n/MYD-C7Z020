#!/usr/bin/env bash
set -euo pipefail

COMMON_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET_PY="${1:-}"

if [[ -n "$TARGET_PY" ]]; then
    [[ -f "$TARGET_PY" ]] || { echo "FAIL: $TARGET_PY nicht gefunden" >&2; exit 1; }
    FIRST_LINE="$(head -n 1 "$TARGET_PY")"
    if [[ "$FIRST_LINE" != "#!/usr/bin/env python3" ]]; then
        echo "FAIL: $TARGET_PY Zeile 1 muss '#!/usr/bin/env python3' sein (gefunden: '$FIRST_LINE')" >&2
        exit 1
    fi
    if [[ ! -x "$TARGET_PY" ]]; then
        echo "FAIL: $TARGET_PY ist nicht ausführbar (chmod +x fehlt)" >&2
        exit 1
    fi
    "$TARGET_PY" --help >/dev/null
    echo "COMMON SHEBANG & DIRECT-EXEC TEST: OK ($TARGET_PY)"
fi

PYTHONPATH="$COMMON_DIR/py" python3 - <<'PY'
import tempfile
from pathlib import Path
from fpga_common import EventPoller, decode_usr_access_ts
from web_base import load_version_info

assert decode_usr_access_ts(0) == "n/a"
assert decode_usr_access_ts(0xFFFFFFFF) == "n/a"
raw = (30 << 27) | (11 << 23) | (26 << 17) | (17 << 12) | (42 << 6) | 40
assert decode_usr_access_ts(raw) == "2026-11-30 17:42:40"

poller = EventPoller(lambda: 0, tag="test")
t0, dt0 = poller.unwrap_us(0xFFFFFF00, tick_hz=100_000_000.0)
t1, dt1 = poller.unwrap_us(0x000000FF, tick_hz=100_000_000.0)
assert dt0 == 0.0
assert t1 > t0 and abs(dt1 - 5.11) < 1e-6

def write_ver(vf: Path, proj="17", major="2", patch="08", sw="1.1.3") -> None:
    sw_ma, sw_mi, sw_pa = sw.split(".")
    vf.write_text(
        f"HW_PROJ={proj}\nHW_MAJOR={major}\nHW_PATCH={patch}\n"
        f"SW_MAJOR={sw_ma}\nSW_MINOR={sw_mi}\nSW_PATCH={sw_pa}\n",
        encoding="utf-8",
    )

with tempfile.TemporaryDirectory() as td:
    vf = Path(td) / "VERSION"
    write_ver(vf, proj="17", major="2", patch="08", sw="1.1.3")
    info = load_version_info(vf)
    assert info["hw_version_expected"] == "0x17020008", info
    assert info["sw_version"] == "1.1.3", info

    for kw in ({"proj": "0x10"}, {"proj": "100"}, {"patch": "10000"}, {"proj": ""}):
        write_ver(vf, **kw)
        try:
            load_version_info(vf)
            raise AssertionError(f"Expected ValueError for {kw}")
        except ValueError:
            pass

    vf.write_text("HW_PROJ=17\nHW_MAJOR=2\nSW_MAJOR=1\nSW_MINOR=1\nSW_PATCH=3\n", encoding="utf-8")
    try:
        load_version_info(vf)
        raise AssertionError("Expected ValueError for missing HW_PATCH")
    except ValueError:
        pass


def sim_drain(events_with_t_s, tick_hz=100_000_000.0, drain_step_s=0.025):
    """Simuliert 25-ms-Drains (Erst EVT_STATUS, dann note_now(REG_TIME_NOW), dann Einträge)."""
    poller = EventPoller(lambda: 0, tag="sim_wrap")
    ev_iter = iter(sorted(events_with_t_s))
    pending = []
    cur_ev = next(ev_iter, None)
    max_t = max((t for t, _ in events_with_t_s), default=0.0)
    out_us = []
    t = 0.0
    while t <= max_t + drain_step_s:
        while cur_ev is not None and cur_ev[0] <= t + 1e-12:
            pending.append(cur_ev)
            cur_ev = next(ev_iter, None)
        now_ticks = int(round(t * tick_hz)) & 0xFFFFFFFF
        poller.note_now(now_ticks)
        while pending:
            _, ev_t = pending.pop(0)
            ev_ticks = int(round(ev_t * tick_hz)) & 0xFFFFFFFF
            t_us, _ = poller.unwrap_us(ev_ticks, tick_hz=tick_hz)
            out_us.append(t_us)
        t += drain_step_s
    return out_us

a_us = sim_drain([(1.0, 1.0), (44.0, 44.0)])
assert abs(a_us[0] - 1_000_000.0) <= 1.0, a_us
assert abs(a_us[1] - 44_000_000.0) <= 1.0, a_us

b_us = sim_drain([(1.0, 1.0), (43.5, 43.5)])
assert abs(b_us[0] - 1_000_000.0) <= 1.0, b_us
assert abs(b_us[1] - 43_500_000.0) <= 1.0, b_us

c_us = sim_drain([(42.94, 42.94)])
assert abs(c_us[0] - 42_940_000.0) <= 1.0, c_us

d_us = sim_drain([(1.0, 1.0), (100.0, 100.0), (200.0, 200.0)])
assert abs(d_us[0] - 1_000_000.0) <= 1.0, d_us
assert abs(d_us[1] - 100_000_000.0) <= 1.0, d_us
assert abs(d_us[2] - 200_000_000.0) <= 1.0, d_us


import time
calls = 0
def tick_cb() -> int:
    global calls
    calls += 1
    return calls

t_poller = EventPoller(tick_cb, tag="th_test")
t_poller.start(0.01)
time.sleep(0.1)
t_poller.stop()
assert calls >= 5, f"Expected >= 5 calls, got {calls}"


import json
import tempfile
import threading
import urllib.error
import urllib.request
from web_base import ReusableThreadingHTTPServer, make_handler

calls_log = []
raise_flag = {"boom": False}
status_boom = {"boom": False}

def fake_events(since_id: int, limit: int):
    if raise_flag["boom"]:
        raise RuntimeError("simulated bus error")
    calls_log.append((since_id, limit))
    return {"ok": True, "since_id": since_id, "limit": limit, "events": []}

with tempfile.TemporaryDirectory() as http_td:
    web_dir = Path(http_td)
    (web_dir / "index.html").write_text("<html><body>ok</body></html>", encoding="utf-8")
    ver_file = web_dir / "VERSION"
    ver_file.write_text(
        "HW_PROJ=18\nHW_MAJOR=1\nHW_PATCH=0\nSW_MAJOR=1\nSW_MINOR=0\nSW_PATCH=0\n",
        encoding="utf-8",
    )
    handler_cls = make_handler(
        web_dir=web_dir,
        version_path=ver_file,
        status_fn=lambda: (_ for _ in ()).throw(RuntimeError("status mem error")) if status_boom["boom"] else {"ok": True},
        events_fn=fake_events,
        post_handlers={},
    )

    srv = ReusableThreadingHTTPServer(("127.0.0.1", 0), handler_cls)
    port = srv.server_address[1]
    th = threading.Thread(target=srv.serve_forever, daemon=True)
    th.start()

    def req(query: str):
        url = f"http://127.0.0.1:{port}/api/events{query}"
        try:
            with urllib.request.urlopen(url, timeout=2.0) as resp:
                return resp.status, json.loads(resp.read().decode("utf-8"))
        except urllib.error.HTTPError as err:
            return err.code, json.loads(err.read().decode("utf-8"))

    try:
        calls_log.clear()
        st, body = req("?since=7&limit=10")
        assert st == 200 and body["ok"] is True and calls_log[-1] == (7, 10)

        st, body = req("?since_id=7")
        assert st == 200 and calls_log[-1] == (7, 500)

        st, body = req("?since=7&since_id=7")
        assert st == 200 and calls_log[-1] == (7, 500)

        st, body = req("?since=7&since_id=8")
        assert st == 400 and body["ok"] is False

        st, body = req("")
        assert st == 200 and calls_log[-1] == (0, 500)

        for bad_q in ("?since=abc", "?since=-1", "?since=1.5", "?limit=0", "?limit=", "?since=7&since_id=abc"):
            st, body = req(bad_q)
            assert st == 400 and body["ok"] is False, (bad_q, st, body)

        st, body = req("?limit=99999")
        assert st == 200 and calls_log[-1] == (0, 2000)

        st, body = req("?since=%37")
        assert st == 200 and calls_log[-1] == (7, 500)

        raise_flag["boom"] = True
        st, body = req("?since=1")
        assert st == 500 and body["ok"] is False
        raise_flag["boom"] = False

        st, body = req("?since=9")
        assert st == 200 and calls_log[-1] == (9, 500)
        st, body = req("?since=7&since_id=07")
        assert st == 200 and body["ok"] is True and calls_log[-1] == (7, 500)

        for bad_uni in ("?since=%DB%B1%DB%B2", "?since=%D9%A1%D9%A2", "?since=%C2%B2"):
            st, body = req(bad_uni)
            assert st == 400 and body["ok"] is False, (bad_uni, st, body)

        st_url = f"http://127.0.0.1:{port}/api/status"
        status_boom["boom"] = True
        try:
            urllib.request.urlopen(st_url, timeout=2.0)
            assert False, "Expected HTTP 500 from /api/status"
        except urllib.error.HTTPError as err:
            s_body = json.loads(err.read().decode("utf-8"))
            assert err.code == 500 and s_body["ok"] is False, (err.code, s_body)
        status_boom["boom"] = False
        with urllib.request.urlopen(st_url, timeout=2.0) as resp:
            assert resp.status == 200 and json.loads(resp.read().decode("utf-8"))["ok"] is True

    finally:
        srv.shutdown()
        srv.server_close()
print("COMMON TIMESTAMP, WRAP & VERSION TEST: OK")
PY

TMP_PROJ="$(mktemp -d)"
trap 'rm -rf "$TMP_PROJ"' EXIT
cat <<VER > "$TMP_PROJ/VERSION"
HW_PROJ=17
HW_MAJOR=2
HW_PATCH=0
SW_MAJOR=1
SW_MINOR=1
SW_PATCH=3
VER

"$COMMON_DIR/scripts/bump_version.sh" "$TMP_PROJ" sw patch >/dev/null
CNT_NO_PFX=$(grep -c "PROJ_HW_VERSION" "$TMP_PROJ/rtl/version.vh")
[[ "$CNT_NO_PFX" -eq 1 ]] || { echo "FAIL: PROJ_HW_VERSION count=$CNT_NO_PFX" >&2; exit 1; }

HW_MACRO_PREFIX="SR_LATCH" "$COMMON_DIR/scripts/bump_version.sh" "$TMP_PROJ" hw patch >/dev/null
grep -q "define SR_LATCH_HW_VERSION 32'h1702_0001" "$TMP_PROJ/rtl/version.vh"
grep -q "define PROJ_HW_VERSION 32'h1702_0001" "$TMP_PROJ/rtl/version.vh"

for bad_content in \
    $'HW_PROJ=0x10\nHW_MAJOR=1\nHW_PATCH=0\nSW_MAJOR=1\nSW_MINOR=0\nSW_PATCH=0' \
    $'HW_PROJ=100\nHW_MAJOR=1\nHW_PATCH=0\nSW_MAJOR=1\nSW_MINOR=0\nSW_PATCH=0' \
    $'HW_PROJ=18\nHW_MAJOR=1\nHW_PATCH=9999\nSW_MAJOR=1\nSW_MINOR=0\nSW_PATCH=0' \
    $'HW_PROJ=\nHW_MAJOR=1\nHW_PATCH=0\nSW_MAJOR=1\nSW_MINOR=0\nSW_PATCH=0' \
    $'HW_PROJ=18\nHW_MAJOR=1\nSW_MAJOR=1\nSW_MINOR=0\nSW_PATCH=0'
do
    printf "%s\n" "$bad_content" > "$TMP_PROJ/VERSION"
    BEFORE_HASH="$(sha256sum "$TMP_PROJ/VERSION" | awk '{print $1}')"
    if "$COMMON_DIR/scripts/bump_version.sh" "$TMP_PROJ" hw patch >/dev/null 2>&1; then
        printf 'FAIL: bump_version.sh hätte abbrechen müssen für:\n%s\n' "$bad_content" >&2
        exit 1
    fi
    AFTER_HASH="$(sha256sum "$TMP_PROJ/VERSION" | awk '{print $1}')"
    [[ "$BEFORE_HASH" == "$AFTER_HASH" ]] || { echo "FAIL: VERSION wurde trotz Fehler verändert" >&2; exit 1; }
done

# Negativtest: Umgebungsvariable HW_PATCH=5 darf fehlendes HW_PATCH in VERSION nicht überdecken
printf '%s\n' 'HW_PROJ=18' 'HW_MAJOR=1' 'SW_MAJOR=1' 'SW_MINOR=0' 'SW_PATCH=0' > "$TMP_PROJ/VERSION"
BEFORE_HASH="$(sha256sum "$TMP_PROJ/VERSION" | awk '{print $1}')"
if HW_PATCH=5 "$COMMON_DIR/scripts/bump_version.sh" "$TMP_PROJ" hw patch >/dev/null 2>&1; then
    echo "FAIL: HW_PATCH=5 in Umgebung hätte bei fehlendem HW_PATCH abbrechen müssen" >&2
    exit 1
fi
AFTER_HASH="$(sha256sum "$TMP_PROJ/VERSION" | awk '{print $1}')"
[[ "$BEFORE_HASH" == "$AFTER_HASH" ]] || { echo "FAIL: VERSION wurde trotz Fehler verändert" >&2; exit 1; }
echo "COMMON BUMP_VERSION & NEGATIVE TESTS: OK"

# --- UNREACHABLE CHECK: kein Code nach return/raise im selben Block ---
python3 - "$COMMON_DIR/py" <<'PYAST'
import ast, sys
from pathlib import Path
bad = []
for f in sorted(Path(sys.argv[1]).glob("*.py")):
    t = ast.parse(f.read_text(encoding="utf-8"))
    for n in ast.walk(t):
        for fld in ("body", "orelse", "finalbody"):
            b = getattr(n, fld, None)
            if isinstance(b, list):
                bad += [f"{f.name}:{st.lineno}" for st in b[:-1]
                        if isinstance(st, (ast.Return, ast.Raise, ast.Continue, ast.Break))]
if bad:
    sys.exit("UNREACHABLE CODE nach: " + ", ".join(bad))
print("COMMON UNREACHABLE CHECK: OK")
PYAST

MS_SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/make_screenshots_common.sh"
set +e
"$MS_SCRIPT" --Live >/dev/null 2>&1
rc_bad_flag=$?
"$MS_SCRIPT" --url >/dev/null 2>&1
rc_missing_url=$?
"$MS_SCRIPT" /tmp /tmp/hook.py extra_pos >/dev/null 2>&1
rc_extra_pos=$?
set -e
[[ "$rc_bad_flag" -eq 2 ]] || { echo "Expected rc=2 for --Live, got $rc_bad_flag" >&2; exit 1; }
[[ "$rc_missing_url" -eq 2 ]] || { echo "Expected rc=2 for --url without arg, got $rc_missing_url" >&2; exit 1; }
[[ "$rc_extra_pos" -eq 2 ]] || { echo "Expected rc=2 for extra positional arg, got $rc_extra_pos" >&2; exit 1; }

python3 - "$MS_SCRIPT" <<'PYEOF'
import socket, subprocess, sys, tempfile
from pathlib import Path

ms_script = sys.argv[1]
with tempfile.TemporaryDirectory() as td:
    pdir = Path(td) / "proj"
    pdir.mkdir()
    (pdir / "VERSION").write_text("HW_PROJ=17\nHW_MAJOR=1\nHW_PATCH=0\nSW_MAJOR=1\nSW_MINOR=0\nSW_PATCH=0\n", encoding="utf-8")
    hook = Path(td) / "hook.py"
    hook.write_text("READ_UI_JS = '() => ({})'\ndef run_shots(page, ctx): pass\n", encoding="utf-8")

    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    sock.bind(("127.0.0.1", 0))
    sock.listen(1)
    busy_port = sock.getsockname()[1]
    try:
        # Hook nutzt einen bereits belegten Port: darf nicht still an bind scheitern
        hook.write_text(
            f"MOCK_URL = 'http://127.0.0.1:{busy_port}'\nREAD_UI_JS = '() => ({{}})'\ndef run_shots(page, ctx): pass\n",
            encoding="utf-8",
        )
        env = {**__import__("os").environ, "PW_VENV": "/proc/no_venv"}
        # 1. Hook ohne READ_UI_JS muss vor Venv-Einrichtung abbrechen
        hook.write_text("def run_shots(page, ctx): pass\n", encoding="utf-8")
        res_no_js = subprocess.run([ms_script, str(pdir), str(hook), "--mock"], env=env, capture_output=True, text=True, timeout=10)
        assert res_no_js.returncode != 0, "Expected non-zero exit when READ_UI_JS is missing"
        assert "READ_UI_JS" in (res_no_js.stdout + res_no_js.stderr), res_no_js.stdout + res_no_js.stderr

        # 2. Unbekannte --only ID gegen SHOT_IDS muss vor Venv-Einrichtung abbrechen
        hook.write_text(
            "SHOT_IDS = ('01', '02')\nREAD_UI_JS = '() => ({})'\ndef run_shots(page, ctx): pass\n",
            encoding="utf-8",
        )
        res_bad_only = subprocess.run(
            [ms_script, str(pdir), str(hook), "--mock", "--only", "01,07"],
            env=env,
            capture_output=True,
            text=True,
            timeout=10,
        )
        assert res_bad_only.returncode != 0, "Expected non-zero exit for unknown --only ID"
        comb_only = res_bad_only.stdout + res_bad_only.stderr
        assert "07" in comb_only and "unbekannte --only id" in comb_only.lower(), comb_only

        # 3. Hook nutzt einen bereits belegten Port: darf nicht still an bind scheitern
        hook.write_text(
            f"SHOT_IDS = ('01', '02')\nMOCK_URL = 'http://127.0.0.1:{busy_port}'\nREAD_UI_JS = '() => ({{}})'\ndef run_shots(page, ctx): pass\n",
            encoding="utf-8",
        )
        res = subprocess.run([ms_script, str(pdir), str(hook), "--mock"], env=env, capture_output=True, text=True, timeout=10)
        assert res.returncode != 0, "Expected non-zero exit when mock port is already in use"
        combined = res.stdout + res.stderr
        assert str(busy_port) in combined and "belegt" in combined.lower(), combined
        # 4. Echter 17_sr_latch-Hook besteht Vorprüfung mit unbekannter --only ID (09)
        real_proj = Path(ms_script).resolve().parents[2] / "17_sr_latch"
        real_hook = real_proj / "scripts/screenshot_hook.py"
        if real_proj.is_dir() and real_hook.is_file():
            res_17 = subprocess.run(
                [ms_script, str(real_proj), str(real_hook), "--mock", "--only", "01,09"],
                env=env,
                capture_output=True,
                text=True,
                timeout=10,
            )
            assert res_17.returncode != 0, "Expected non-zero exit for unknown --only ID on 17_sr_latch hook"
            comb_17 = res_17.stdout + res_17.stderr
            assert "09" in comb_17 and "unbekannte --only id" in comb_17.lower(), comb_17
    finally:
        sock.close()
PYEOF

echo "MAKE_SCREENSHOTS_COMMON CLI & PORT TESTS: OK"
python3 - "$COMMON_DIR/py" <<'PYEOF'
import sys
sys.path.insert(0, sys.argv[1])  # unabhaengig vom Arbeitsverzeichnis (CI startet in 17_sr_latch)
from fpga_common import EventPoller
p = EventPoller(read_fn=lambda: 0)
t1, dt1 = p.unwrap_us(1000)
t2, dt2 = p.unwrap_us(1500)
assert t1 == 10.0 and dt1 == 0.0 and dt2 == 5.0, (t1, dt1, dt2)
p.reset_delta()
t3, dt3 = p.unwrap_us(9000)
assert t3 == 90.0 and dt3 == 0.0, (t3, dt3)
print("COMMON EVENTPOLLER RESET_DELTA: OK")
PYEOF

# Grundbaustein-Vorlage 99_bbtpl: geplante Namen muessen den Namenstest von new_project.sh bestehen
# (NN 98, weil -n sonst an einem schon angelegten Projekt scheitert)
if [[ -d "$COMMON_DIR/../99_bbtpl/rtl" ]]; then
    for pn in mux decoder full_adder ripple_adder comparator shift_reg counter_lfsr fsm; do
        "$COMMON_DIR/scripts/new_project.sh" -n --from 99_bbtpl 98 "$pn" >/dev/null \
            || { echo "FAIL: Projektname '$pn' scheitert am Namenstest gegen 99_bbtpl" >&2; exit 1; }
    done
    echo "COMMON TEMPLATE NAME TESTS: OK (8 Namen gegen 99_bbtpl)"
fi
