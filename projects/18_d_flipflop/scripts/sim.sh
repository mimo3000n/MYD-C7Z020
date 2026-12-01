#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COMMON_DIR="$(cd "$ROOT/../common" && pwd)"
BUILD_DIR="$ROOT/build"
VVP_OUT="$BUILD_DIR/tb_d_flipflop.vvp"
LOG_OUT="$BUILD_DIR/sim.log"

mkdir -p "$BUILD_DIR"

SRCS=(
    "$ROOT/rtl/d_flipflop_core.v"
    "$ROOT/rtl/evt_detect.v"
    "$COMMON_DIR/rtl/evt_log.v"
    "$ROOT/tb/tb_d_flipflop.v"
)

for f in "${SRCS[@]}"; do
    [[ -f "$f" ]] || { echo "Missing source file: $f" >&2; exit 1; }
done

set +e
iverilog -Wall -g2012 -I "$ROOT/rtl" -o "$VVP_OUT" "${SRCS[@]}" >"$LOG_OUT" 2>&1
RC_IV=$?
if [[ $RC_IV -ne 0 ]]; then
    cat "$LOG_OUT" >&2
    exit "$RC_IV"
fi

vvp "$VVP_OUT" >>"$LOG_OUT" 2>&1
RC_VVP=$?
set -e

cat "$LOG_OUT"
if [[ $RC_VVP -ne 0 ]]; then
    exit "$RC_VVP"
fi

if ! grep -Eq '^Summary: ([1-9][0-9]*)/\1 passed \(failed=0\)$' "$LOG_OUT"; then
    echo "ERROR: Missing or failing Summary line in $LOG_OUT" >&2
    exit 1
fi
