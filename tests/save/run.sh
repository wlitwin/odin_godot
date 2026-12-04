#!/usr/bin/env bash
# Saver regression — ResourceSaver.save() must write a .odin script to disk (OdinResourceFormatSaver),
# and ResourceSaver.set_uid() on a scene must reach the scene file past it.
# Reuses the showcase project's built dlls. Prints SAVE_TEST_OK.
set -euo pipefail
ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
source "$ROOT/tests/platform.sh"
PROJ="$ROOT/tests/showcase"

# The starter templates ship the SDK style, which is the repository's own odinfmt.json,
# and the starter projects keep Godot's script editor on 4-space indentation.
for template in "$ROOT/build/template/odinfmt.json" "$ROOT/build/template/replay/odinfmt.json" \
    "$ROOT/examples/box3d_starter/odinfmt.json"; do
    if ! cmp -s "$ROOT/odinfmt.json" "$template"; then
        echo "SAVE_TEST_FAIL: $template differs from the repository's odinfmt.json"
        exit 1
    fi
done
for project in "$ROOT/build/template/replay/project.godot" "$ROOT/examples/box3d_starter/project.godot"; do
    if ! awk '/^\[/ { section = $0 }
        section == "[editor_overrides]" && $0 == "text_editor/behavior/indent/type=1" { type = 1 }
        section == "[editor_overrides]" && $0 == "text_editor/behavior/indent/size=4" { size = 1 }
        END { exit !(type && size) }' "$project"; then
        echo "SAVE_TEST_FAIL: $project lacks the 4-space editor_overrides indent settings"
        exit 1
    fi
done

bash "$ROOT/build/build_scripts.sh" "$PROJ"
export ODIN_SCRIPTS_DLL="$PROJ/bin/libodinscripts.${ODIN_GODOT_TEST_LIB_EXT}"
GODOT="$GODOT" ODIN_GODOT_ROOT="$ROOT" bash "$ROOT/build/import_project.sh" "$PROJ" || exit 1
# Assert the format-on-save path only where odinfmt exists (it ships with ols; the nix
# dev shell has it). Elsewhere the save test still covers the raw write path.
if command -v odinfmt >/dev/null 2>&1; then
    export SAVE_TEST_EXPECT_FMT=1
    # Style lookup probes outside the repository: test_save.gd plants odinfmt.json files
    # here. The no-config probe needs a directory with no odinfmt.json above it.
    SAVE_TEST_STYLE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/odin-save-style.XXXXXX")"
    export SAVE_TEST_STYLE_DIR
    trap 'rm -rf "$SAVE_TEST_STYLE_DIR"' EXIT
    dir="$SAVE_TEST_STYLE_DIR"
    while [[ "$dir" != "/" && -n "$dir" ]]; do
        dir="$(dirname "$dir")"
        if [[ -f "$dir/odinfmt.json" ]]; then
            echo "SAVE_TEST_FAIL: $dir/odinfmt.json sits above the style probe directory; set TMPDIR elsewhere"
            exit 1
        fi
    done
fi
OUT="$("$GODOT" --headless --path "$PROJ" --script test_save.gd 2>&1 || true)"
echo "$OUT" | grep -E "SAVE_TEST_OK|SAVE_TEST_FAIL|SAVE_TEST_.*_DEBUG" || true
echo "$OUT" | grep -q "SAVE_TEST_OK"
