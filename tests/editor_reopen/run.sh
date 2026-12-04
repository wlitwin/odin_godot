#!/usr/bin/env bash
# ----------------------------------------------------------------------------
# Headless editor sessions leave untouched Odin sources byte-identical and keep real edits.
#
# A project whose .godot/editor/ state lists open script tabs is opened by headless editors
# with editor preferences that make Godot touch those tabs: indent type Tabs with
# convert-indent-on-save (Godot's defaults), and external-editor mode enabled with no
# executable. Godot runs in self-contained mode from a copy of the engine, so the
# preferences are the fixture's, never the machine's.
#
#   1. The checked import (build/import_project.sh) passes: no ERROR lines, in particular
#      no failed external-editor launch while the tabs are reopened, and none for the tab
#      of the generated res://scripts/odin_godot_scripts.gen.odin the layout also lists.
#   2. After that import and after a longer --quit-after session, every source file and
#      the generated file are byte-identical, no `.uid` file appears beside a generated
#      file, and the saved tab list still names both scripts and the generated file.
#   2a. The generated file reopens as a read-only tab, cannot be attached to a node, and
#      an authored script still can be (generated.gd).
#   3. The headless editor's external-editor override is in effect, and saving the
#      project settings from a tool does not write it to project.godot.
#   4. An edit typed into an open tab and left unsaved when a tool calls SceneTree.quit()
#      reaches the disk through the editor's exit flush; the untouched tab stays as it is.
#      Without a project indent override Godot writes that edit with tabs.
#   5. Project > Tools > Set Up Odin Scripts gives a project without scripts the template's
#      res://odinfmt.json and the project-level 4-space indent override, and not the
#      headless external-editor override.
#   6. In that project, a script edited and saved through the script editor keeps 4-space
#      indentation although Godot's indent type is Tabs and odinfmt is unavailable.
#
# Prints EDITOR_REOPEN_OK. Evidence stays in the printed work directory on failure.
# Run inside the Nix dev shell:  nix develop --command bash tests/editor_reopen/run.sh
# ----------------------------------------------------------------------------
set -euo pipefail

ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
source "$ROOT/tests/platform.sh"
HERE="$ROOT/tests/editor_reopen"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/odin-editor-reopen.XXXXXX")"
echo "editor_reopen evidence: $WORK"

fail() {
    echo "EDITOR_REOPEN_FAIL: $*"
    exit 1
}

# The text edit.gd types (its APPENDED constant).
APPENDED=$'\nreopen_probe :: proc() -> int {\n    value := 1\n    return value\n}\n'

# Same non-whitespace bytes in both files.
same_ignoring_whitespace() {
    python3 -c 'import re, sys
a, b = (re.sub(rb"\s", b"", open(p, "rb").read()) for p in sys.argv[1:3])
sys.exit(0 if a == b else 1)' "$1" "$2"
}

# ---- an engine copy with its own editor preferences ----
ENGINE="$WORK/engine"
mkdir -p "$ENGINE/editor_data"
REAL_GODOT="$(python3 -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "$(command -v "$GODOT")")"
case "$REAL_GODOT" in
    */Contents/MacOS/*)
        # The signed macOS executable needs its bundle; clone it (APFS) when possible.
        BUNDLE="${REAL_GODOT%/Contents/MacOS/*}"
        /bin/cp -c -R "$BUNDLE" "$ENGINE/" 2>/dev/null || /bin/cp -R "$BUNDLE" "$ENGINE/"
        EDITOR_GODOT="$ENGINE/$(basename "$BUNDLE")/Contents/MacOS/$(basename "$REAL_GODOT")"
        ;;
    *)
        cp "$REAL_GODOT" "$ENGINE/"
        EDITOR_GODOT="$ENGINE/$(basename "$REAL_GODOT")"
        ;;
esac
touch "$ENGINE/_sc_"
GODOT_BRANCH="$("$GODOT" --version | cut -d. -f1-2)"
cat > "$ENGINE/editor_data/editor_settings-$GODOT_BRANCH.tres" <<'EOF'
[gd_resource type="EditorSettings" format=3]

[resource]
text_editor/behavior/indent/type = 0
text_editor/behavior/indent/size = 4
text_editor/behavior/files/convert_indent_on_save = true
text_editor/behavior/files/restore_scripts_on_load = true
text_editor/external/use_external_editor = true
text_editor/external/exec_path = ""
EOF

# ---- a project with two scripts open in saved editor tabs ----
PROJ="$WORK/project"
mkdir -p "$PROJ/scripts" "$PROJ/.godot/editor"
cat > "$PROJ/project.godot" <<'EOF'
config_version=5
[application]
config/name="Editor Reopen"
[rendering]
renderer/rendering_method="gl_compatibility"
EOF
cp "$ROOT/examples/survivors/odin_godot.gdextension" "$PROJ/odin_godot.gdextension"
cp "$HERE/probe.gd" "$HERE/setup.gd" "$HERE/edit.gd" "$HERE/generated.gd" "$PROJ/"
# The sources are written here rather than kept as .odin files in the repository, so the
# repository formatter leaves them alone: tally.odin is deliberately not odinfmt-clean,
# so a formatter run in any style changes it.
GOLDEN="$WORK/golden"
mkdir -p "$GOLDEN"
cat > "$GOLDEN/mover.odin" <<'EOF'
package reopen_fixture

import gd "godot:godot"

Mover :: struct {
    owner: gd.Node2d,
    speed: f32 `gd:"export"`,
}

mover_ready :: proc(self: ^Mover) {
    if self.speed == 0 {
        self.speed = 10
    }

    tally_add(1)
}
EOF
cat > "$GOLDEN/tally.odin" <<'EOF'
package reopen_fixture

import "core:fmt"

total: int

tally_add :: proc(amount: int) {
    total+=amount
    if total>100 {
        fmt.println("tally",   total)
    }
}
EOF
cp "$GOLDEN/mover.odin" "$GOLDEN/tally.odin" "$PROJ/scripts/"
# A generated file can be open in a saved tab, for example after Find in Files opened it.
# The tabs are listed by name, the order in which the script editor saves them.
GENERATED=odin_godot_scripts.gen.odin
OPEN_SCRIPTS='open_scripts=["res://scripts/mover.odin", "res://scripts/odin_godot_scripts.gen.odin", "res://scripts/tally.odin"]'
cat > "$PROJ/.godot/editor/editor_layout.cfg" <<EOF
[ScriptEditor]

$OPEN_SCRIPTS
selected_script="res://scripts/tally.odin"
open_help=[]
EOF

bash "$ROOT/build/build_scripts.sh" "$PROJ" > "$WORK/build.log" 2>&1 || {
    tail -n 40 "$WORK/build.log"
    fail "scripts build failed (log: $WORK/build.log)"
}
export ODIN_SCRIPTS_DLL="$PROJ/bin/libodinscripts.${ODIN_GODOT_TEST_LIB_EXT}"
[[ -f "$PROJ/scripts/$GENERATED" ]] || fail "the build wrote no res://scripts/$GENERATED"
cp "$PROJ/scripts/$GENERATED" "$GOLDEN/$GENERATED"

source_unchanged() {
    local name="$1" what="$2"

    if ! cmp -s "$GOLDEN/$name.odin" "$PROJ/scripts/$name.odin"; then
        diff "$GOLDEN/$name.odin" "$PROJ/scripts/$name.odin" | sed 's/\t/<TAB>/g' | head -n 20 || true
        fail "$what rewrote res://scripts/$name.odin"
    fi
}

sources_unchanged() {
    source_unchanged mover "$1"
    source_unchanged tally "$1"
    source_unchanged "${GENERATED%.odin}" "$1"

    if [[ -n "$(find "$PROJ" -name '*.gen.odin.uid')" ]]; then
        fail "$1 wrote a .uid file beside a generated file: $(find "$PROJ" -name '*.gen.odin.uid')"
    fi
}

# ---- 1 + 2: the checked import, then a longer session ----
GODOT="$EDITOR_GODOT" ODIN_GODOT_ROOT="$ROOT" bash "$ROOT/build/import_project.sh" "$PROJ" "$WORK/import.log" ||
    fail "checked import failed (log: $WORK/import.log)"
grep -q "Loading plugin window layout" "$WORK/import.log" || fail "the import never reopened the saved layout"
sources_unchanged "the headless import"
echo "  ok  checked import passes and leaves the reopened scripts as they were"

set +e
"$EDITOR_GODOT" --editor --headless --path "$PROJ" --quit-after 120 > "$WORK/session.log" 2>&1
RC=$?
set -e
[[ "$RC" -eq 0 ]] || fail "headless editor session exited $RC (log: $WORK/session.log)"

if grep -q "Couldn't open external text editor" "$WORK/session.log"; then
    fail "the headless session tried to launch the external editor"
fi

sources_unchanged "the --quit-after session"
grep -qxF "$OPEN_SCRIPTS" "$PROJ/.godot/editor/editor_layout.cfg" ||
    fail "the saved tab list changed: $(grep open_scripts "$PROJ/.godot/editor/editor_layout.cfg")"
echo "  ok  --quit-after session leaves the scripts and the saved tab list as they were"

# ---- 2a: the generated file's tab is read-only and the file cannot be attached ----
set +e
"$EDITOR_GODOT" --editor --headless --path "$PROJ" --script generated.gd > "$WORK/generated.log" 2>&1
set -e
grep -q "EDITOR_REOPEN_GENERATED_OK" "$WORK/generated.log" || {
    grep "EDITOR_REOPEN_GENERATED" "$WORK/generated.log" || tail -n 20 "$WORK/generated.log"
    fail "generated-file driver failed (log: $WORK/generated.log)"
}
sources_unchanged "the generated-file driver"
echo "  ok  the generated file reopens read-only and cannot be attached to a node"

# ---- 3: the override is in memory only ----
set +e
"$EDITOR_GODOT" --editor --headless --path "$PROJ" --script probe.gd > "$WORK/probe.log" 2>&1
set -e
grep -q "EDITOR_REOPEN_PROBE_OK" "$WORK/probe.log" || {
    grep "EDITOR_REOPEN_PROBE" "$WORK/probe.log" || tail -n 20 "$WORK/probe.log"
    fail "headless editor override probe failed (log: $WORK/probe.log)"
}

if grep -q "editor_overrides" "$PROJ/project.godot"; then
    fail "the headless override was saved to project.godot"
fi

sources_unchanged "the settings probe"
echo "  ok  headless override active and absent from the saved project.godot"

# ---- 4: an unsaved edit survives the exit flush ----
set +e
EDIT_SCRIPT=res://scripts/tally.odin EDIT_MODE=quit \
    "$EDITOR_GODOT" --editor --headless --path "$PROJ" --script edit.gd > "$WORK/edit_quit.log" 2>&1
set -e
grep -q "EDITOR_REOPEN_EDIT_DONE mode=quit" "$WORK/edit_quit.log" || {
    grep "EDITOR_REOPEN_EDIT" "$WORK/edit_quit.log" || tail -n 20 "$WORK/edit_quit.log"
    fail "edit driver failed (log: $WORK/edit_quit.log)"
}
{
    cat "$GOLDEN/tally.odin"
    printf '%s' "$APPENDED"
} > "$WORK/tally_edited.odin"
same_ignoring_whitespace "$WORK/tally_edited.odin" "$PROJ/scripts/tally.odin" || {
    sed 's/\t/<TAB>/g' "$PROJ/scripts/tally.odin"
    fail "the unsaved edit to res://scripts/tally.odin did not reach the disk"
}
grep -q $'\t' "$PROJ/scripts/tally.odin" ||
    fail "expected Godot's tab conversion in the flushed tally.odin (fixture indent type Tabs)"
source_unchanged mover "the exit flush after an edit in another tab"
source_unchanged "${GENERATED%.odin}" "the exit flush after an edit in another tab"
echo "  ok  an unsaved edit reaches the disk at exit; the untouched tabs stay as they were"

# ---- 5: Set Up Odin Scripts brings the template's odinfmt.json and indent override ----
FRESH="$WORK/fresh"
mkdir -p "$FRESH/bin"
cat > "$FRESH/project.godot" <<'EOF'
config_version=5
[application]
config/name="Editor Reopen Setup"
[rendering]
renderer/rendering_method="gl_compatibility"
EOF
cp "$PROJ/odin_godot.gdextension" "$PROJ/setup.gd" "$PROJ/edit.gd" "$FRESH/"
cp "$PROJ/bin/libodin_godot.${ODIN_GODOT_TEST_LIB_EXT}" "$FRESH/bin/"
python3 "$ROOT/build/box3d_profile.py" --prepare-import "$FRESH" > "$WORK/fresh_prepare.log" 2>&1
set +e
env -u ODIN_SCRIPTS_DLL ODIN_GODOT_ROOT="$ROOT" \
    "$EDITOR_GODOT" --editor --headless --path "$FRESH" --script setup.gd > "$WORK/setup.log" 2>&1
set -e
grep -q "EDITOR_REOPEN_SETUP_OK" "$WORK/setup.log" || {
    grep "EDITOR_REOPEN_SETUP\|odin_godot:" "$WORK/setup.log" || tail -n 20 "$WORK/setup.log"
    fail "Set Up Odin Scripts driver failed (log: $WORK/setup.log)"
}
cmp -s "$ROOT/build/template/scripts/hello.odin" "$FRESH/scripts/hello.odin" ||
    fail "Set Up Odin Scripts did not create res://scripts/hello.odin from the template"
cmp -s "$ROOT/build/template/odinfmt.json" "$FRESH/odinfmt.json" ||
    fail "res://odinfmt.json is missing or differs from build/template/odinfmt.json"
has_indent_override() {
    awk '/^\[/ { section = $0 }
        section == "[editor_overrides]" && $0 == "text_editor/behavior/indent/type=1" { type = 1 }
        section == "[editor_overrides]" && $0 == "text_editor/behavior/indent/size=4" { size = 1 }
        END { exit !(type && size) }' "$1"
}
has_indent_override "$FRESH/project.godot" ||
    fail "project.godot lacks the 4-space indent override: $(cat "$FRESH/project.godot")"
if grep -q "use_external_editor" "$FRESH/project.godot"; then
    fail "the headless external-editor override was saved by Set Up Odin Scripts"
fi
echo "  ok  Set Up Odin Scripts adds the template's odinfmt.json and the 4-space indent override"

# ---- 6: the override keeps Godot's own save on 4 spaces ----
NO_ODINFMT="$WORK/no-odinfmt"
printf '#!/bin/sh\nexit 1\n' > "$NO_ODINFMT"
chmod +x "$NO_ODINFMT"
set +e
env -u ODIN_SCRIPTS_DLL ODIN_GODOT_ROOT="$ROOT" ODINFMT="$NO_ODINFMT" EDIT_SCRIPT=res://scripts/hello.odin EDIT_MODE=save \
    "$EDITOR_GODOT" --editor --headless --path "$FRESH" --script edit.gd > "$WORK/edit_save.log" 2>&1
set -e
grep -q "EDITOR_REOPEN_EDIT_DONE mode=save" "$WORK/edit_save.log" || {
    grep "EDITOR_REOPEN_EDIT" "$WORK/edit_save.log" || tail -n 20 "$WORK/edit_save.log"
    fail "edit driver failed in the Set Up project (log: $WORK/edit_save.log)"
}
{
    cat "$ROOT/build/template/scripts/hello.odin"
    printf '%s' "$APPENDED"
} > "$WORK/hello_edited.odin"
same_ignoring_whitespace "$WORK/hello_edited.odin" "$FRESH/scripts/hello.odin" ||
    fail "the edit saved through the script editor is missing from res://scripts/hello.odin"

if grep -q $'\t' "$FRESH/scripts/hello.odin"; then
    sed 's/\t/<TAB>/g' "$FRESH/scripts/hello.odin"
    fail "Godot converted res://scripts/hello.odin to tabs despite the project indent override"
fi

grep -q '^    value := 1$' "$FRESH/scripts/hello.odin" || fail "the saved edit lost its 4-space indentation"
echo "  ok  with the override, a script saved through the editor keeps 4-space indentation"

rm -rf "$WORK"
echo "EDITOR_REOPEN_OK"
