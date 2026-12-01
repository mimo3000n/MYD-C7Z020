#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJ_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
COMMON_DIR="$(cd "$PROJ_DIR/../common" && pwd)"

echo "=== [1/3] Pruefe common/ ==="
test -d "$COMMON_DIR/scripts" && test -d "$COMMON_DIR/py" && test -d "$COMMON_DIR/rtl"
PW_VENV="/proc/no_venv" "$COMMON_DIR/scripts/test_common.sh"
"$COMMON_DIR/scripts/sim_common.sh"

echo "=== [2/3] Verzeichnisse & VERSION anlegen ==="
mkdir -p \
  "$PROJ_DIR/rtl" \
  "$PROJ_DIR/sw/web_ui" \
  "$PROJ_DIR/scripts" \
  "$PROJ_DIR/vivado" \
  "$PROJ_DIR/tb" \
  "$PROJ_DIR/docs/images" \
  "$PROJ_DIR/docs/schematics" \
  "$PROJ_DIR/.github/workflows"

cat > "$PROJ_DIR/VERSION" <<'VEOF'
HW_PROJ=18
HW_MAJOR=0
HW_PATCH=1
SW_MAJOR=0
SW_MINOR=1
SW_PATCH=0
VEOF

cat > "$PROJ_DIR/rtl/version.vh" <<'HEOF'
`ifndef VERSION_VH
`define VERSION_VH

`define D_FLIPFLOP_HW_VERSION 32'h1800_0001

`endif
HEOF

echo "=== [3/3] LF-Zeilenenden & Ausfuehrungsrechte setzen ==="
find "$PROJ_DIR" -maxdepth 3 -type f \( -name "*.sh" -o -name "*.py" -o -name "*.v" -o -name "*.vh" \) -exec sed -i 's/\r$//' {} +
chmod +x "$PROJ_DIR/scripts/new_project.sh"
echo "FERTIG: $PROJ_DIR"
