#!/usr/bin/env bash
# hw_smoke.sh - Bitstream laden und sw/hw_smoke.py am Board ausfuehren (ohne Dashboard)
# Aufruf: scripts/hw_smoke.sh [--runs N] [--jit-p 0..3]
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COMMON_PY_DIR="$(cd "$ROOT/../common/py" && pwd)"
TARGET_HOST="root@192.168.50.2"
REMOTE_DIR="/root/19_ttl_7474"
BIT_BIN="$ROOT/build/ttl_7474.bit.bin"
[[ -f "$BIT_BIN" ]] || { echo "Bitstream fehlt: $BIT_BIN (zuerst scripts/build.sh)" >&2; exit 1; }

# [_]web.py: das Muster trifft "_web.py", aber nicht die eigene Shell-Kommandozeile
ssh -n "$TARGET_HOST" "mkdir -p '$REMOTE_DIR/common_py'; for p in \$(pgrep -f '[_]web.py'); do kill \$p; done; true"
echo "Board: Verzeichnis bereit, Web-Backend gestoppt"
scp -q "$BIT_BIN" "$TARGET_HOST:/lib/firmware/ttl_7474.bit.bin"
ssh -n "$TARGET_HOST" "echo 0 > /sys/class/fpga_manager/fpga0/flags && echo ttl_7474.bit.bin > /sys/class/fpga_manager/fpga0/firmware && cat /sys/class/fpga_manager/fpga0/state"
scp -q "$ROOT/VERSION" "$ROOT/sw/hw_smoke.py" "$TARGET_HOST:$REMOTE_DIR/"
scp -q "$COMMON_PY_DIR/fpga_common.py" "$TARGET_HOST:$REMOTE_DIR/common_py/"
mkdir -p "$ROOT/build"
ssh -n "$TARGET_HOST" "cd '$REMOTE_DIR' && python3 hw_smoke.py $*" | tee "$ROOT/build/hw_smoke_$(date +%Y%m%d_%H%M%S).txt"
