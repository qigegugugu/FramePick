#!/bin/bash
# Internal test build: includes YUZE_* selftest/screenshot hooks via compile flag.
# Never distribute this app; Release build must use ./scripts/build_app.sh.
set -euo pipefail
cd "$(dirname "$0")/.."
FRAMEPICK_INTERNAL_TESTING=1 exec ./scripts/build_app.sh "$@"
