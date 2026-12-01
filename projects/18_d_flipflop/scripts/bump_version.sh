#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VER_FILE="$ROOT/VERSION"
HDR_FILE="$ROOT/rtl/version.vh"

if [[ $# -ne 2 ]]; then
    echo "Usage: $0 {hw|sw} {patch|minor|major}" >&2
    exit 1
fi

DOMAIN="$1"
PART="$2"

[[ -f "$VER_FILE" ]] || { echo "Missing VERSION file: $VER_FILE" >&2; exit 1; }

# shellcheck disable=SC1090
source "$VER_FILE"

for k in HW_PROJ HW_MAJOR HW_PATCH SW_MAJOR SW_MINOR SW_PATCH; do
    val="${!k:-}"
    [[ "$val" =~ ^[0-9]+$ ]] || { echo "Invalid $k in VERSION: '$val'" >&2; exit 1; }
done

case "$DOMAIN" in
    hw)
        case "$PART" in
            patch) HW_PATCH=$((HW_PATCH + 1)) ;;
            major) HW_MAJOR=$((HW_MAJOR + 1)); HW_PATCH=0 ;;
            *) echo "Invalid HW part: $PART (use patch or major)" >&2; exit 1 ;;
        esac
        ;;
    sw)
        case "$PART" in
            patch) SW_PATCH=$((SW_PATCH + 1)) ;;
            minor) SW_MINOR=$((SW_MINOR + 1)); SW_PATCH=0 ;;
            major) SW_MAJOR=$((SW_MAJOR + 1)); SW_MINOR=0; SW_PATCH=0 ;;
            *) echo "Invalid SW part: $PART (use patch, minor, or major)" >&2; exit 1 ;;
        esac
        ;;
    *)
        echo "Invalid domain: $DOMAIN (use hw or sw)" >&2
        exit 1
        ;;
esac

cat > "$VER_FILE" <<VEOF
HW_PROJ=$HW_PROJ
HW_MAJOR=$HW_MAJOR
HW_PATCH=$HW_PATCH
SW_MAJOR=$SW_MAJOR
SW_MINOR=$SW_MINOR
SW_PATCH=$SW_PATCH
VEOF

HEX_VER=$(printf "32'h%02X%02X_%04X" "$HW_PROJ" "$HW_MAJOR" "$HW_PATCH")
mkdir -p "$(dirname "$HDR_FILE")"
cat > "$HDR_FILE" <<HEOF
\`ifndef VERSION_VH
\`define VERSION_VH

\`define D_FLIPFLOP_HW_VERSION $HEX_VER

\`endif
HEOF

sed -i 's/\r$//' "$VER_FILE" "$HDR_FILE"
echo "Updated VERSION: HW ${HW_PROJ}.${HW_MAJOR}.${HW_PATCH} ($HEX_VER), SW v${SW_MAJOR}.${SW_MINOR}.${SW_PATCH}"
