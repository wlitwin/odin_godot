#!/usr/bin/env bash
set -euo pipefail
ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}";export ODIN_GODOT_ROOT="$ROOT"
source "$ROOT/tests/import_project.sh"
PROJ="$ROOT/tests/godot_lifetimes";work="${GODOT_LIFETIMES_LOGS:-$(mktemp -d)}";mkdir -p "$work"
echo "Godot lifetime logs: $work"
if [[ "${REPLAY_PREBUILT:-0}" != 1 ]];then bash "$ROOT/build/build_scripts.sh" "$PROJ" >"$work/build.log" 2>&1;fi
case "$(uname -s)" in Darwin) ext=dylib ;; Linux) ext=so ;; *) ext=dll ;; esac
export ODIN_SCRIPTS_DLL="$PROJ/bin/libodinscripts.$ext"
odin_godot_test_import "$PROJ" "$ODIN_SCRIPTS_DLL" "$work/import.log"
"$GODOT" --headless --path "$PROJ" --quit-after 600 >"$work/run.log" 2>&1
cat "$work/run.log";rg -q GODOT_LIFETIMES_OK "$work/run.log"
# gd.get_node_as is exercised with one wrong-class lookup and one missing path, which
# produce exactly these two engine errors; any other error fails the run.
expected_a='ERROR: get_node_as "Hud/Score": the node is a Label, not a Node2D'
expected_b='ERROR: Node not found: "Hud/Missing"'
[[ "$(rg -cF "$expected_a" "$work/run.log")" == 1 ]] || exit 1
[[ "$(rg -cF "$expected_b" "$work/run.log")" == 1 ]] || exit 1
if rg -v -F -e "$expected_a" -e "$expected_b" "$work/run.log" | rg -q 'SCRIPT ERROR|ERROR:|instances were leaked|resources still in use';then exit 1;fi
odin check "$PROJ/scripts" -collection:godot="$ROOT" -target:freestanding_wasm32 -no-entry-point -custom-attribute:gd_method
