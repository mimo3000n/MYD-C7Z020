#!/usr/bin/env bash
# sim.sh - alle Testbenches von 21_alu8_slice (iverilog -Wall -g2012)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$ROOT/build"
R="$ROOT/rtl"; T="$ROOT/tb"

mkdir -p "$BUILD_DIR"

run_tb() {   # run_tb TB_NAME QUELLE... (der Testbench selbst kommt automatisch dazu)
    local tb_name="$1"; shift
    local vvp_out="$BUILD_DIR/${tb_name}.vvp"
    local log_out="$BUILD_DIR/${tb_name}.log"
    local srcs=("$@" "$T/${tb_name}.v")

    for f in "${srcs[@]}"; do
        [[ -f "$f" ]] || { echo "Missing source file: $f" >&2; exit 1; }
    done

    set +e
    iverilog -Wall -g2012 -I "$R" -o "$vvp_out" "${srcs[@]}" >"$log_out" 2>&1
    local rc_iv=$?
    if [[ $rc_iv -ne 0 ]]; then
        cat "$log_out" >&2
        return "$rc_iv"
    fi

    vvp -n "$vvp_out" >>"$log_out" 2>&1
    local rc_vvp=$?
    set -e

    cat "$log_out"
    if [[ $rc_vvp -ne 0 ]]; then
        return "$rc_vvp"
    fi

    if ! grep -Eq '^Summary: ([1-9][0-9]*)/\1 passed \(failed=0\)$' "$log_out"; then
        echo "ERROR: Missing or failing Summary line in $log_out" >&2
        return 1
    fi
}

run_tb tb_alu4_slice "$R/alu4_slice.v"
run_tb tb_alu8_ref   "$R/alu8_ref.v" "$T/ref_alu_8bit_04.v"
run_tb tb_alu8_slice "$R/alu4_slice.v" "$R/alu8_slice_core.v" "$R/alu8_ref.v" "$T/ref_alu_8bit_04.v"
run_tb tb_alu_selftest "$R/alu4_slice.v" "$R/alu8_slice_core.v" "$R/alu8_ref.v" "$R/alu_selftest.v"
run_tb tb_axi_alu8_slice "$R/alu4_slice.v" "$R/alu8_slice_core.v" "$R/alu8_ref.v" "$R/alu_selftest.v" \
       "$R/evt_detect.v" "$ROOT/../common/rtl/evt_log.v" "$R/axi_alu8_slice.v"
