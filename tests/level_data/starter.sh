#!/usr/bin/env bash
# The Replay starter reads the coin's x from the Coin node in main.tscn. Moving
# the Coin in a copy of the scene moves where a player can take it, with no code
# edit (level.py). Prints LEVEL_STARTER_OK.
set -euo pipefail
ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
export ODIN_GODOT_ROOT="$ROOT"
work="${LEVEL_DATA_OUT:-$(mktemp -d)}"
mkdir -p "$work/build"
cp -R "$ROOT/build/template/replay/." "$work/build/"
cp "$ROOT/examples/survivors/odin_godot.gdextension" "$work/build/"
bash "$ROOT/build/build_scripts.sh" "$work/build" >/dev/null
python3 "$ROOT/tests/level_data/level.py" starter "$work/build" "$work"
