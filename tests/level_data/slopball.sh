#!/usr/bin/env bash
# Kit examples/slopball reads its kickoff spot, goal zones and spawn points from
# slopball.tscn. Moving the Kickoff marker and the first left spawn marker in a
# copy of the scene moves where the ball rests and where the host's kicker
# starts, with no code edit (level.py). Prints LEVEL_SLOPBALL_OK.
set -euo pipefail
ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
export ODIN_GODOT_ROOT="$ROOT"
work="${LEVEL_DATA_OUT:-$(mktemp -d)}"
bash "$ROOT/build/build_scripts.sh" "$ROOT/examples/slopball" >/dev/null
python3 "$ROOT/tests/level_data/level.py" slopball "$ROOT/examples/slopball" "$work"
