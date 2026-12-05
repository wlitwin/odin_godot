#!/usr/bin/env bash
set -euo pipefail
ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}";export ODIN_GODOT_ROOT="$ROOT"
work="$1"
# Most steps write to a log and stop the script on failure; say which step
# failed and show how each log ends, since nothing else would be printed.
trap 'status=$?; echo "replay_steam_room: the command at line $LINENO of ${BASH_SOURCE[0]##*/} failed with status $status"; for log in "$work"/*.log; do [[ -f "$log" ]] || continue; echo "== ${log##*/} ends:"; tail -n 30 "$log"; done' ERR
python3 "$ROOT/tests/replay_steam_room/prepare.py" "$work"
case "$(uname -s)" in Darwin) ext=dylib;;Linux) ext=so;;*) exit 1;;esac
for kind in project coordinator;do
 project="$work/$kind"
 bash "$ROOT/build/build_scripts.sh" "$project" >"$work/$kind-build.log" 2>&1
 ODIN_SCRIPTS_DLL="$project/bin/libodinscripts.$ext" "$GODOT" --headless --path "$project" --editor --quit-after 120 >"$work/$kind-import.log" 2>&1
 if rg -q 'SCRIPT ERROR|ERROR:' "$work/$kind-import.log";then tail -40 "$work/$kind-import.log";exit 1;fi
 python3 "$ROOT/tests/replay_comparison/wait_builds.py" "$project" "$work/$kind-wait.json"
 bash "$ROOT/build/build_scripts.sh" "$project" >"$work/$kind-final-build.log" 2>&1
done
odin check "$work/project/scripts" -collection:godot="$ROOT" -target:freestanding_wasm32 -no-entry-point -custom-attribute:gd_method >"$work/wasm.log" 2>&1
