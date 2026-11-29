#!/usr/bin/env bash
set -euo pipefail

PROJ_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET="root@192.168.50.2"
REMOTE_DIR="/root/15_jk_flipflop"
NO_FPGA=0
MODE="py"

for arg in "$@"; do
    case "$arg" in
        --no-fpga) NO_FPGA=1 ;;
        --py)      MODE="py" ;;
        --c)       MODE="c" ;;
        *) echo "Unbekannte Option: $arg" >&2; exit 1 ;;
    esac
done

echo "[1/4] Laufende Webserver auf Port 8080 stoppen..."
ssh -T "$TARGET" <<'REMOTE'
for sig in -TERM -KILL; do
    PIDS=$(netstat -tlnp 2>/dev/null | awk '/:8080[[:space:]]/ {split($NF,a,"/"); if (a[1] ~ /^[0-9]+$/) print a[1]}')
    PIDS="$PIDS $(ps | awk '/(_web|web\.py|\/root\/[0-9][0-9]_)/ && !/awk/ && !/ssh/ {print $1}')"
    for p in $PIDS; do
        kill "$sig" "$p" 2>/dev/null || true
    done
    sleep 0.4
done
REMOTE

if [ "$NO_FPGA" -eq 0 ]; then
    echo "[2/4] Bitstream laden (/lib/firmware/jk_flipflop.bit.bin)..."
    scp -q "$PROJ_DIR/out/jk_flipflop.bit.bin" "$TARGET:/lib/firmware/jk_flipflop.bit.bin"
    ssh "$TARGET" 'echo 0 > /sys/class/fpga_manager/fpga0/flags && echo jk_flipflop.bit.bin > /sys/class/fpga_manager/fpga0/firmware'
else
    echo "[2/4] FPGA-Load uebersprungen (--no-fpga)."
fi

ssh "$TARGET" "mkdir -p $REMOTE_DIR/ui_assets"

if [ "$MODE" = "py" ]; then
    echo "[3/4] Python-Server & UI-Assets deployen & starten..."
    scp -q "$PROJ_DIR/sw/jk_ff_web.py" "$TARGET:$REMOTE_DIR/jk_ff_web.py"
    scp -q "$PROJ_DIR"/out/ui_assets/* "$TARGET:$REMOTE_DIR/ui_assets/"
    ssh "$TARGET" "chmod +x $REMOTE_DIR/jk_ff_web.py"
    ssh -n "$TARGET" "nohup python3 $REMOTE_DIR/jk_ff_web.py >/var/log/jk_ff_web.log 2>&1 </dev/null &"
else
    echo "[3/4] C-Server deployen & starten..."
    scp -q "$PROJ_DIR/out/jk_ff_web" "$TARGET:$REMOTE_DIR/jk_ff_web"
    ssh "$TARGET" "chmod +x $REMOTE_DIR/jk_ff_web"
    ssh -n "$TARGET" "nohup $REMOTE_DIR/jk_ff_web >/var/log/jk_ff_web.log 2>&1 </dev/null &"
fi

sleep 0.6

echo "[4/4] Live-Verifikation..."
ssh "$TARGET" 'cat /var/log/jk_ff_web.log'
curl -s http://192.168.50.2:8080/api/status
echo ""
echo "Dashboard: http://192.168.50.2:8080 (Ctrl+F5)"
