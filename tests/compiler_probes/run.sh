#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# This check exists to catch the compiler's threading crashes, so the suite must
# not run a crashed compile a second time here.
export ODIN_GODOT_COMPILER_RETRY=0
python3 "$ROOT/tests/compiler_probes/run.py"
