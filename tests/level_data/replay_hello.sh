#!/usr/bin/env bash
# Replay examples/replay_hello reads its arena's walls from walls.tscn, which
# hello.tscn and network.tscn instance. Moving the crate in a copy of the scene
# moves where a walking player stops, with no code edit (level.py). Prints
# LEVEL_REPLAY_HELLO_OK.
set -euo pipefail
ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
export ODIN_GODOT_ROOT="$ROOT"
work="${LEVEL_DATA_OUT:-$(mktemp -d)}"
bash "$ROOT/build/build_scripts.sh" "$ROOT/examples/replay_hello" >/dev/null
python3 "$ROOT/tests/level_data/level.py" replay_hello "$ROOT/examples/replay_hello" "$work"
