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
from fpga_common import EventPoller, decode_usr_access_ts

assert decode_usr_access_ts(0) == "n/a"
assert decode_usr_access_ts(0xFFFFFFFF) == "n/a"
# 30.11.2026 17:42:40 -> tag=30 (0x1E), mon=11 (0xB), yr=26 (0x1A), hr=17 (0x11), min=42 (0x2A), sec=40 (0x28)
raw = (30 << 27) | (11 << 23) | (26 << 17) | (17 << 12) | (42 << 6) | 40
assert decode_usr_access_ts(raw) == "2026-11-30 17:42:40"

poller = EventPoller(lambda: 0, tag="test")
t0, dt0 = poller.unwrap_us(0xFFFFFF00, tick_hz=100_000_000.0)
t1, dt1 = poller.unwrap_us(0x000000FF, tick_hz=100_000_000.0)
assert dt0 == 0.0
assert t1 > t0 and abs(dt1 - 5.11) < 1e-6, f"Unexpected wrap: t0={t0}, t1={t1}, dt1={dt1}"
print("COMMON TIMESTAMP & WRAP TEST: OK")
PY
