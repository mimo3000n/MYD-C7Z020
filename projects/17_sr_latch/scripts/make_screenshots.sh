#!/usr/bin/env bash
set -euo pipefail

PROJ_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec "$PROJ_DIR/../common/scripts/make_screenshots_common.sh" \
    "$PROJ_DIR" "$PROJ_DIR/scripts/screenshot_hook.py" "$@"
