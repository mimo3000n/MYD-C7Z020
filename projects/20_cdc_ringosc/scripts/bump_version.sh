#!/usr/bin/env bash
# bump_version.sh - Wrapper auf common/scripts/bump_version.sh mit festem Praefix
# Aufruf: ./scripts/bump_version.sh {hw [patch|major] | sw [patch|minor|major] | show}
set -euo pipefail
PROJ_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PREFIX="CDC_RINGOSC"
COMMON="$PROJ_DIR/../common/scripts/bump_version.sh"
VH="$PROJ_DIR/rtl/version.vh"

case "${1:-show}" in
    show) cat "$PROJ_DIR/VERSION"; grep "_HW_VERSION" "$VH"; exit 0 ;;
    hw|sw) ;;
    *) echo "Verwendung: $0 {hw [patch|major] | sw [patch|minor|major] | show}" >&2; exit 1 ;;
esac

HW_MACRO_PREFIX="$PREFIX" "$COMMON" "$PROJ_DIR" "$1" "${2:-patch}"
grep -q "define ${PREFIX}_HW_VERSION " "$VH" || {
    echo "FEHLER: ${PREFIX}_HW_VERSION fehlt in rtl/version.vh" >&2; exit 1; }
