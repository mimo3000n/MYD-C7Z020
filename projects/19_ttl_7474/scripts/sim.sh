#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COMMON_DIR="$(cd "$ROOT/../common" && pwd)"
BUILD_DIR="$ROOT/build"

mkdir -p "$BUILD_DIR"

run_tb() {
    local tb_name="$1"
    local vvp_out="$BUILD_DIR/${tb_name}.vvp"
    local log_out="$BUILD_DIR/${tb_name}.log"
    local srcs=(
        "$ROOT/rtl/ttl7474_nand.v"
        "$ROOT/rtl/ttl7474_beh.v"
        "$ROOT/rtl/ttl_7474_core.v"
        "$ROOT/rtl/evt_detect.v"
        "$COMMON_DIR/rtl/evt_log.v"
        "$ROOT/tb/${tb_name}.v"
    )

    if [[ "$tb_name" == "tb_axi_ttl_7474" ]]; then
        srcs=("$ROOT/rtl/axi_ttl_7474.v" "${srcs[@]}")
    fi

    for f in "${srcs[@]}"; do
        [[ -f "$f" ]] || { echo "Missing source file: $f" >&2; exit 1; }
    done

    set +e
    iverilog -Wall -g2012 -I "$ROOT/rtl" -o "$vvp_out" "${srcs[@]}" >"$log_out" 2>&1
    local rc_iv=$?
    if [[ $rc_iv -ne 0 ]]; then
        cat "$log_out" >&2
        return "$rc_iv"
    fi

    vvp "$vvp_out" >>"$log_out" 2>&1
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

run_tb "tb_ttl7474_nand"
run_tb "tb_ttl_7474"
run_tb "tb_axi_ttl_7474"
