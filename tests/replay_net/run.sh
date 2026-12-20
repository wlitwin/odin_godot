#!/usr/bin/env bash
set -euo pipefail
ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
"${ODIN:-odin}" test "$ROOT/tests/replay_net" -collection:godot="$ROOT" -out:"$work/net_tests"
"${ODIN:-odin}" check "$ROOT/tests/replay_net/wasm" -collection:godot="$ROOT" -target:freestanding_wasm32 -no-entry-point
"${ODIN:-odin}" test "$ROOT/tests/replay_large" -collection:godot="$ROOT" -define:REPLAY_NET_SEATS=64 -out:"$work/large_tests"
echo "REPLAY_NET_OK"
