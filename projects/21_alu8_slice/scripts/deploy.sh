#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COMMON_PY_DIR="$(cd "$ROOT/../common/py" && pwd)"
TARGET_HOST="root@192.168.50.2"
REMOTE_DIR="/root/21_alu8_slice"
BIT_BIN="$ROOT/build/alu8_slice.bit.bin"
NO_FPGA="${1:-}"

if [[ "$NO_FPGA" != "--no-fpga" ]]; then
    "$ROOT/scripts/sim.sh"
fi

if [[ -x "$ROOT/scripts/test_sw.sh" ]]; then
    "$ROOT/scripts/test_sw.sh"
fi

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

if [[ "$NO_FPGA" != "--no-fpga" ]]; then
    [[ -f "$BIT_BIN" ]] || { echo "Missing bitstream bin: $BIT_BIN" >&2; exit 1; }
    scp "$BIT_BIN" "$TARGET_HOST:/lib/firmware/alu8_slice.bit.bin"
    ssh -n "$TARGET_HOST" "sh -c '
      if [ -e /sys/class/fpga_manager/fpga0/firmware ]; then
        echo 0 > /sys/class/fpga_manager/fpga0/flags
        echo alu8_slice.bit.bin > /sys/class/fpga_manager/fpga0/firmware
      else
        echo 0 > /sys/class/fpga_manager/fpga0/flags
        cp /lib/firmware/alu8_slice.bit.bin /dev/xdevcfg || true
      fi
    '"
fi

scp "$ROOT/VERSION" "$ROOT/sw/alu8_slice_web.py" "$ROOT/sw/alu_model.py" "$TARGET_HOST:$REMOTE_DIR/"
scp "$ROOT/sw/web_ui/index.html" "$TARGET_HOST:$REMOTE_DIR/web_ui/"
scp "$COMMON_PY_DIR/fpga_common.py" "$COMMON_PY_DIR/web_base.py" "$TARGET_HOST:$REMOTE_DIR/common_py/"

ssh -o ConnectTimeout=5 "$TARGET_HOST" "sh -s" <<EOF_START
cd '$REMOTE_DIR'
setsid python3 -u ./alu8_slice_web.py --host 0.0.0.0 --port 8080 </dev/null >/var/log/alu8_slice_web.log 2>&1 &
EOF_START
sleep 1.2

ssh -n "$TARGET_HOST" "python3 -c \"import urllib.request; data = urllib.request.urlopen('http://127.0.0.1:8080/api/status', timeout=5).read().decode(); print(data)\""
