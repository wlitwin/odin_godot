#!/usr/bin/env bash
set -euo pipefail
root="${ODIN_GODOT_ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"
work=$(mktemp -d "${TMPDIR:-/tmp}/replay-door-project.XXXXXX")
echo "Testing in $work"
cp -R "$root/build/template/replay/." "$work/"
cp "$root/examples/survivors/odin_godot.gdextension" "$work/"
# The documented edits must apply exactly: no fuzz (-F0) and no shifted hunks.
applied=$(cd "$work" && patch -p1 -F0 < "$root/tests/replay_locked_door/reference.patch") || {
    echo "$applied"
    echo "REPLAY_LOCKED_DOOR_FAIL: the door edits no longer apply to the Replay starter"
    exit 1
}
if grep -q 'offset' <<<"$applied"; then
    echo "$applied"
    echo "REPLAY_LOCKED_DOOR_FAIL: the door edits apply only at shifted lines"
    exit 1
fi
export ODIN_GODOT_ROOT="$root"
# The build regenerates shared/game/replay_model.gen.odin from the patched model.
bash "$root/build/build_scripts.sh" "$work"
cp "$root/tests/replay_locked_door/correction.odin.txt" "$work/shared/game/correction_test.odin"
odin test "$work/shared/game" -collection:godot="$root"
rm "$work/shared/game/correction_test.odin"
bash "$root/build/import_project.sh" "$work"
python3 "$work/dev/check_door.py"
