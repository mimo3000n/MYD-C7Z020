#!/usr/bin/env bash
set -euo pipefail

COMMON_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
mkdir -p "$COMMON_DIR/build"

WARN_OUT="$(iverilog -Wall -g2012 -o "$COMMON_DIR/build/tb_evt_log.vvp" \
    "$COMMON_DIR/rtl/evt_log.v" \
    "$COMMON_DIR/tb/tb_evt_log.v" 2>&1)"

if [[ -n "$WARN_OUT" ]]; then
    echo "$WARN_OUT" >&2
    echo "FAIL: iverilog -Wall meldete Warnungen" >&2
    exit 1
fi

SIM_OUT="$(vvp "$COMMON_DIR/build/tb_evt_log.vvp")"
echo "$SIM_OUT"

if ! grep -q "failed=0)" <<<"$SIM_OUT"; then
    echo "FAIL: Simulation meldete Fehler" >&2
    exit 1
fi
