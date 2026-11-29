#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

BOARD="root@192.168.50.2"
REMOTE_DIR="/root/16_jk_counter_sync_async"
BIT_NAME="jk_counter.bit.bin"
LOG_FILE="/var/log/jk_counter_web.log"

NO_FPGA=0
for arg in "$@"; do
    case "$arg" in
        --no-fpga) NO_FPGA=1 ;;
        *) echo "Unknown arg: $arg"; exit 1 ;;
    esac
done

echo "[DEPLOY] Preparing remote directories on $BOARD..."
ssh -n "$BOARD" "mkdir -p $REMOTE_DIR/web_ui $REMOTE_DIR/schematics /lib/firmware"

if [[ "$NO_FPGA" -eq 0 ]]; then
    echo "[DEPLOY] Copying bitstream $BIT_NAME..."
    scp -q out/"$BIT_NAME" "$BOARD:/lib/firmware/$BIT_NAME"
    echo "[DEPLOY] Programming Zynq-7020 PL via FPGA Manager..."
    ssh -n "$BOARD" "echo 0 > /sys/class/fpga_manager/fpga0/flags && echo $BIT_NAME > /sys/class/fpga_manager/fpga0/firmware && cat /sys/class/fpga_manager/fpga0/state"
fi

echo "[DEPLOY] Copying Python server, Web UI & schematics..."
scp -q sw/jk_counter_web.py "$BOARD:$REMOTE_DIR/"
scp -q sw/web_ui/* "$BOARD:$REMOTE_DIR/web_ui/"
if ls docs/schematics/*.svg >/dev/null 2>&1; then
    scp -q docs/schematics/*.svg "$BOARD:$REMOTE_DIR/schematics/"
fi

echo "[DEPLOY] Stopping previous port-8080 web servers (BusyBox-safe)..."
ssh -n "$BOARD" 'for pid in $(ps | awk "/jk_counter_web|jk_ff_web|counter_web|cpu_web/ && !/awk/ {print \$1}"); do kill "$pid" 2>/dev/null || true; done; sleep 0.5'
ssh -n "$BOARD" "chmod +x $REMOTE_DIR/jk_counter_web.py"

echo "[DEPLOY] Starting jk_counter_web.py on port 8080..."
ssh -n "$BOARD" "nohup python3 $REMOTE_DIR/jk_counter_web.py --port 8080 --ui-dir $REMOTE_DIR/web_ui --schem-dir $REMOTE_DIR/schematics >$LOG_FILE 2>&1 </dev/null &"

sleep 1.0
echo "[DEPLOY] Verifying REST API http://192.168.50.2:8080/api/status ..."
curl -fsS http://192.168.50.2:8080/api/status | head -c 300
echo ""
echo "[DEPLOY] Ready: http://192.168.50.2:8080"
