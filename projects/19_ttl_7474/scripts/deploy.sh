#!/usr/bin/env bash
# deploy.sh [--no-fpga] [--no-test]
#   --no-fpga  Bitstream nicht laden (nur Software), sim.sh entfaellt
#   --no-test  test_sw.sh vorher nicht ausfuehren
# Listet jede Datei mit Groesse und SHA-256 (16 Zeichen), prueft sie nach dem Kopieren auf dem
# Board und wartet bis zu 20 s auf das Web-Backend; sonst Ende von /var/log/ttl_7474_web.log.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COMMON_PY_DIR="$(cd "$ROOT/../common/py" && pwd)"
BASE="$(cd "$ROOT/.." && pwd)/"
TARGET_HOST="root@192.168.50.2"
REMOTE_DIR="/root/19_ttl_7474"
BIT_BIN="$ROOT/build/ttl_7474.bit.bin"
NO_FPGA=0; NO_TEST=0
for a in "$@"; do
    case "$a" in
        --no-fpga) NO_FPGA=1 ;;
        --no-test) NO_TEST=1 ;;
        *) echo "Unbekannte Option: $a" >&2; exit 2 ;;
    esac
done

# lokal:remote
FILES=(
    "$ROOT/VERSION:$REMOTE_DIR/VERSION"
    "$ROOT/sw/ttl_7474_web.py:$REMOTE_DIR/ttl_7474_web.py"
    "$ROOT/sw/web_ui/index.html:$REMOTE_DIR/web_ui/index.html"
    "$COMMON_PY_DIR/fpga_common.py:$REMOTE_DIR/common_py/fpga_common.py"
    "$COMMON_PY_DIR/web_base.py:$REMOTE_DIR/common_py/web_base.py"
)
[[ $NO_FPGA == 0 ]] && FILES+=("$BIT_BIN:/lib/firmware/ttl_7474.bit.bin")

if [[ $NO_FPGA == 0 ]]; then "$ROOT/scripts/sim.sh"; fi
if [[ $NO_TEST == 0 && -x "$ROOT/scripts/test_sw.sh" ]]; then "$ROOT/scripts/test_sw.sh"; fi

echo "=== Deploy nach $TARGET_HOST ($(grep -E '^HW_|^SW_' "$ROOT/VERSION" | tr '\n' ' '))"
for f in "${FILES[@]}"; do
    l="${f%%:*}"; [[ -f "$l" ]] || { echo "fehlt: $l" >&2; exit 1; }
    printf '  %-34s %8s B  %s\n' "${l#"$BASE"}" "$(stat -c %s "$l")" "$(sha256sum "$l" | cut -c1-16)"
done

ssh -n "$TARGET_HOST" "mkdir -p '$REMOTE_DIR/common_py' '$REMOTE_DIR/web_ui'"
ssh -o ConnectTimeout=5 "$TARGET_HOST" "sh -s" <<'PYSTOP_REMOTE'
python3 - <<'PYSTOP'
import os, signal, time
for p in os.listdir("/proc"):
    if p.isdigit() and int(p) != os.getpid():
        try:
            cmd = open(f"/proc/{p}/cmdline", "rb").read().replace(b"\x00", b" ").decode(errors="ignore")
        except OSError:
            continue
        if "_web.py" in cmd:
            try:
                os.kill(int(p), signal.SIGTERM)
            except OSError:
                pass
time.sleep(0.4)
PYSTOP
PYSTOP_REMOTE

for f in "${FILES[@]}"; do scp -q "${f%%:*}" "$TARGET_HOST:${f#*:}"; done

# Pruefsummen auf dem Board gegen lokal
remote_list=""; for f in "${FILES[@]}"; do remote_list+=" ${f#*:}"; done
mapfile -t RSUM < <(ssh -n "$TARGET_HOST" "python3 -c \"import hashlib,sys
for p in sys.argv[1:]: print(hashlib.sha256(open(p,'rb').read()).hexdigest()[:16])\" $remote_list")
i=0; bad=0
for f in "${FILES[@]}"; do
    l="$(sha256sum "${f%%:*}" | cut -c1-16)"
    if [[ "${RSUM[$i]:-}" != "$l" ]]; then echo "  ABWEICHUNG ${f#*:}: Board ${RSUM[$i]:-?} lokal $l" >&2; bad=1; fi
    i=$((i + 1))
done
[[ $bad == 0 ]] && echo "  Pruefsummen auf dem Board: alle ${#FILES[@]} gleich" || exit 1

if [[ $NO_FPGA == 0 ]]; then
    ssh -n "$TARGET_HOST" "sh -c '
      echo 0 > /sys/class/fpga_manager/fpga0/flags
      if [ -e /sys/class/fpga_manager/fpga0/firmware ]; then
        echo ttl_7474.bit.bin > /sys/class/fpga_manager/fpga0/firmware
      else
        cp /lib/firmware/ttl_7474.bit.bin /dev/xdevcfg || true
      fi
    '"
    echo "  Bitstream geladen"
fi

ssh -o ConnectTimeout=5 "$TARGET_HOST" "sh -s" <<EOF_START
cd '$REMOTE_DIR'
setsid python3 -u ./ttl_7474_web.py --host 0.0.0.0 --port 8080 </dev/null >/var/log/ttl_7474_web.log 2>&1 &
EOF_START

for _ in $(seq 1 20); do
    sleep 1
    if out=$(ssh -n "$TARGET_HOST" "python3 -c \"import json,urllib.request; s=json.load(urllib.request.urlopen('http://127.0.0.1:8080/api/status', timeout=3)); print(s['version'], 'SW', s['sw_version'], 'hw_ok', s['hw_ok'])\"" 2>/dev/null); then
        echo "  Web-Backend laeuft: $out"
        exit 0
    fi
done
echo "  Web-Backend antwortet nach 20 s nicht; Ende des Logs:" >&2
ssh -n "$TARGET_HOST" "tail -20 /var/log/ttl_7474_web.log" >&2
exit 1
