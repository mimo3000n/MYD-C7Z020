#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

NO_FPGA=0
if [[ "${1:-}" == "--no-fpga" ]]; then
    NO_FPGA=1
fi

TARGET="root@192.168.50.2"
REMOTE_DIR="/root/17_sr_latch"

echo ">>> Bereite Zielverzeichnis ${REMOTE_DIR} auf ${TARGET} vor ..."
ssh -n "$TARGET" "mkdir -p ${REMOTE_DIR}/web_ui"

if [[ $NO_FPGA -eq 0 ]]; then
    if [[ ! -f build/sr_latch.bit.bin ]]; then
        echo "Fehler: build/sr_latch.bit.bin fehlt. Erst ./scripts/build.sh ausfuehren." >&2
        exit 1
    fi
    echo ">>> Beende eventuelle Altprozesse vor FPGA-Load ..."
ssh -n "${TARGET}" 'for pid in $(ps | awk "/sr_latch_web\.py/ && !/awk/ {print \$1}"); do kill -9 "$pid" 2>/dev/null || true; done'
echo ">>> Lade Bitstream nach /lib/firmware/sr_latch.bit.bin ..."
    scp build/sr_latch.bit.bin "${TARGET}:/lib/firmware/sr_latch.bit.bin"
    ssh -n "$TARGET" "echo 0 > /sys/class/fpga_manager/fpga0/flags && echo sr_latch.bit.bin > /sys/class/fpga_manager/fpga0/firmware"
else
    echo ">>> --no-fpga: ueberspringe FPGA-Programmierung."
fi

echo ">>> Kopiere Web-Backend & UI ..."
scp VERSION "${TARGET}:${REMOTE_DIR}/VERSION"
scp sw/sr_latch_web.py "${TARGET}:${REMOTE_DIR}/sr_latch_web.py"
scp sw/web_ui/index.html sw/web_ui/style.css sw/web_ui/app.js "${TARGET}:${REMOTE_DIR}/web_ui/"

echo ">>> Beende eventuelle Altprozesse auf Port 8080 ..."
ssh -n "$TARGET" "
  pids=\$(netstat -tlnp 2>/dev/null | awk '/:8080 / {split(\$NF, a, \"/\"); if (a[1] ~ /^[0-9]+\$/) print a[1]}' | sort -u)
  if [ -z \"\$pids\" ]; then
    pids=\$(ps 2>/dev/null | awk '/_web|web\.py|\/root\/[0-9][0-9]_/ {print \$1}')
  fi
  for p in \$pids; do
    kill -TERM \"\$p\" 2>/dev/null || true
  done
  sleep 0.5
  for p in \$pids; do
    kill -KILL \"\$p\" 2>/dev/null || true
  done
"

echo ">>> Setze Ausführungsrechte ..."
ssh -n "$TARGET" "chmod +x ${REMOTE_DIR}/sr_latch_web.py"

echo ">>> Starte sr_latch_web.py im Hintergrund ..."
ssh -n "$TARGET" "nohup python3 ${REMOTE_DIR}/sr_latch_web.py --host 0.0.0.0 --port 8080 >/var/log/sr_latch_web.log 2>&1 </dev/null &"
sleep 1

echo ">>> Prüfe /api/status auf http://192.168.50.2:8080 ..."
ssh -n "$TARGET" "python3 -c 'import urllib.request; print(urllib.request.urlopen(\"http://127.0.0.1:8080/api/status\", timeout=3).read().decode())'"
echo ""
echo ">>> Deploy erfolgreich: http://192.168.50.2:8080"
