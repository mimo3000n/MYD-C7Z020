#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec "$ROOT/../common/scripts/make_screenshots_common.sh" \
  "$ROOT" \
  "$ROOT/scripts/screenshot_hook.py" \
  "$@"
