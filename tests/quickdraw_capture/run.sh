#!/usr/bin/env bash
set -euo pipefail
root="${ODIN_GODOT_ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"
out="${QUICKDRAW_CAPTURE_OUT:-$(mktemp -d "${TMPDIR:-/tmp}/quickdraw-capture.XXXXXX")}"
echo "Capture directory: $out"
mkdir -p "$out"
source "$root/tests/platform.sh"
export ODIN_GODOT_ROOT="$root"
for project in quickdraw replay_quickdraw; do
    mkdir "$out/$project"
    rsync -a --exclude=.git --exclude=bin --exclude=.godot --exclude='*.gen.odin' --exclude=.cooplogs "$root/examples/$project/" "$out/$project/"
    bash "$root/build/build_scripts.sh" "$out/$project"
    ODIN_SCRIPTS_DLL="$out/$project/bin/libodinscripts.$ODIN_GODOT_TEST_LIB_EXT" bash "$root/build/import_project.sh" "$out/$project"
done
python3 "$root/tests/quickdraw_capture/run.py" "$out" "$ODIN_GODOT_TEST_LIB_EXT"
