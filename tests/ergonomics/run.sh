#!/usr/bin/env bash
# Build (via the codegen pipeline) + run the ergonomic-helpers scene headless.
# Greps for ERGONOMICS_OK. Run inside the Nix dev shell, e.g.:
#   nix develop --command bash -c 'bash tests/ergonomics/run.sh'
set -euo pipefail

ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
source "$ROOT/tests/platform.sh"
PROJ="$ROOT/tests/ergonomics"

# Build the scripts dll (Tester + boot) + the core dll.
bash "$ROOT/build/build_scripts.sh" "$PROJ"

# Make the scripts dll path unambiguous for the core's dynlib load.
export ODIN_SCRIPTS_DLL="$PROJ/bin/libodinscripts.${ODIN_GODOT_TEST_LIB_EXT}"

# First pass: write .godot/extension_list.cfg + import so the runtime loads the extension.
GODOT="$GODOT" ODIN_GODOT_ROOT="$ROOT" bash "$ROOT/build/import_project.sh" "$PROJ" || exit 1

# Run the headless ergonomics test.
log="$(mktemp)"
trap 'rm -f "$log"' EXIT
"$GODOT" --headless --path "$PROJ" --script test_ergonomics.gd 2>&1 | tee "$log"
if rg -q 'SCRIPT ERROR|^ERROR:|instances were leaked|resources still in use' "$log"; then exit 1; fi
rg -q '^ERGONOMICS_OK$' "$log"
