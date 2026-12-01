#!/usr/bin/env bash
set -euo pipefail

COMMON_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
mkdir -p "$COMMON_DIR/build"

set +e
WARN_OUT="$(iverilog -Wall -g2012 -o "$COMMON_DIR/build/tb_evt_log.vvp" \
    "$COMMON_DIR/rtl/evt_log.v" \
    "$COMMON_DIR/tb/tb_evt_log.v" 2>&1)"
IV_RC=$?
set -e

if [[ $IV_RC -ne 0 || -n "$WARN_OUT" ]]; then
    [[ -n "$WARN_OUT" ]] && printf '%s\n' "$WARN_OUT" >&2
    echo "FAIL: iverilog -Wall fehlgeschlagen (rc=$IV_RC) oder meldete Warnungen" >&2
    exit 1
fi

set +e
SIM_OUT="$(vvp "$COMMON_DIR/build/tb_evt_log.vvp" 2>&1)"
SIM_RC=$?
set -e

printf '%s\n' "$SIM_OUT"

if [[ $SIM_RC -ne 0 ]]; then
    echo "FAIL: vvp beendet mit rc=$SIM_RC" >&2
    exit "$SIM_RC"
fi

if ! grep -Eq '^Summary: ([1-9][0-9]*)/\1 passed \(failed=0\)$' <<<"$SIM_OUT"; then
    echo "FAIL: Erwartete Summary-Zeile 'Summary: N/N passed (failed=0)' (N>=1) fehlt" >&2
    exit 1
fi
