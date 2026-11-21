#!/usr/bin/env bash
set -euo pipefail
root="${ODIN_GODOT_ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"
source "$root/tests/platform.sh"
work=$(mktemp -d "${TMPDIR:-/tmp}/kit-coop-transfers.XXXXXX")
echo "Testing in $work"
mkdir "$work/project" "$work/barrier"
rsync -a --exclude=bin --exclude=.godot --exclude='*.gen.odin' --exclude=.cooplogs "$root/examples/cavecrawl/" "$work/project/"
cp "$root/tests/kit_coop_transfers/probe.odin" "$work/project/scripts/"
cp "$root/tests/kit_coop_transfers/drive.gd" "$work/project/"
# A quiet floor isolates the two transactions from NPC damage and loot.
sed -e 's/wave_counts = .*/wave_counts = PackedInt32Array(0, 0)/' -e 's/torches = 2/torches = 1/' "$root/examples/cavecrawl/levels/level_1.tres" > "$work/project/levels/level_1.tres"
echo "torch_price = 1" >> "$work/project/levels/level_1.tres"
export ODIN_GODOT_ROOT="$root"
bash "$root/build/build_scripts.sh" "$work/project"
export ODIN_SCRIPTS_DLL="$work/project/bin/libodinscripts.$ODIN_GODOT_TEST_LIB_EXT"
bash "$root/build/import_project.sh" "$work/project"
python3 "$root/tests/kit_coop_transfers/run.py" "$work"
