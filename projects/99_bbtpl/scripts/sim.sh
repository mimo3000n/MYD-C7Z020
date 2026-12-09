#!/usr/bin/env bash
# sim.sh - alle Testbenches tb/tb_*.v mit allen rtl/*.v (Icarus), dann Gegenproben:
#   jedes `ifdef BUG_xxx in rtl/ oder tb/ muss mindestens eine Testbench scheitern lassen;
#   mit Yosys: ohne Makro kein Latch, jedes `ifdef LATCH_xxx muss ein Latch erzeugen.
# Aufruf: ./scripts/sim.sh [tb_name]   (ohne Argument: alles)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COMMON_DIR="$(cd "$ROOT/../common" && pwd)"
BUILD_DIR="$ROOT/build"
mkdir -p "$BUILD_DIR"
mapfile -t RTL < <(ls "$ROOT"/rtl/*.v)
RTL+=("$COMMON_DIR/rtl/evt_log.v")
TOP="$(basename "$(ls "$ROOT"/rtl/axi_*.v)" .v)"

# run_tb NAME [DEFINE] -> 0 = Summary ohne Fehler
run_tb() {
    local tb="$1" def="${2:-}" tag="$1${2:+_$2}"
    local vvp="$BUILD_DIR/$tag.vvp" log="$BUILD_DIR/$tag.log"
    iverilog -Wall -g2012 -I "$ROOT/rtl" ${def:+-D "$def"} -s "$tb" -o "$vvp" \
        "${RTL[@]}" "$ROOT/tb/$tb.v" >"$log" 2>&1 || return 1
    vvp -n "$vvp" >>"$log" 2>&1 || return 1
    grep -Eq '^Summary: ([1-9][0-9]*)/\1 passed \(failed=0\)$' "$log"
}

mapfile -t TBS < <(cd "$ROOT/tb" && ls tb_*.v | sed 's/\.v$//')
[[ $# -ge 1 ]] && TBS=("$1")
for tb in "${TBS[@]}"; do
    if run_tb "$tb"; then
        echo "$(grep -E '^Summary' "$BUILD_DIR/$tb.log")  [$tb]"
    else
        cat "$BUILD_DIR/$tb.log" >&2; echo "FEHLER: $tb" >&2; exit 1
    fi
done
[[ $# -ge 1 ]] && exit 0

# Gegenproben: absichtlicher Fehler muss auffallen
for m in $(grep -ho '`ifdef BUG_[A-Z0-9_]*' "$ROOT"/rtl/*.v "$ROOT"/tb/*.v | sort -u | cut -c8-); do
    hit=""
    for tb in "${TBS[@]}"; do run_tb "$tb" "$m" || hit="$tb"; done
    [[ -n "$hit" ]] || { echo "FEHLER: Gegenprobe $m faellt keiner Testbench auf" >&2; exit 1; }
    echo "Gegenprobe $m: erkannt ($hit)"
done

# Latch-Pruefung mit Yosys (in der CI ohne Yosys uebersprungen)
if command -v yosys >/dev/null; then
    yq() { yosys -q -p "read_verilog -I $ROOT/rtl $1 ${RTL[*]}; hierarchy -top $TOP; proc; select $2 t:\$dlatch" \
        >"$BUILD_DIR/yosys_latch.log" 2>&1; }
    yq "" -assert-none || { cat "$BUILD_DIR/yosys_latch.log" >&2; echo "FEHLER: Latch im Design" >&2; exit 1; }
    echo "Latch-Pruefung (Yosys): keine Latches"
    for m in $(grep -ho '`ifdef LATCH_[A-Z0-9_]*' "$ROOT"/rtl/*.v | sort -u | cut -c8-); do
        yq "-D$m" -assert-any || { echo "FEHLER: $m erzeugt kein Latch" >&2; exit 1; }
        echo "Latch-Uebung $m: Latch erkannt"
    done
else
    echo "Hinweis: yosys fehlt - Latch-Pruefung uebersprungen"
fi
