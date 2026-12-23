#!/usr/bin/env bash
set -euo pipefail
ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
"${ODIN:-odin}" test "$ROOT/tests/replay_perception" -collection:godot="$ROOT" -out:"$work/perception_tests"
"${ODIN:-odin}" check "$ROOT/replay/perception" -target:freestanding_wasm32 -no-entry-point
echo REPLAY_PERCEPTION_OK
