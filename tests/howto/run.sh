#!/usr/bin/env bash
# The how-to pages (docs/howto) carry complete code. This check keeps that code
# true: listings.py compares every listing on every page with a working
# project, and each recipe's project is then built and played.
#
# A recipe is docs/howto/<framework>/<name>.md plus tests/howto/<framework>/<name>/:
#   files/        the files that differ from the core project the page starts from
#   test/driver.gd  what each window does and prints (extends the shared driver); optional
#   test/act.sh     the scenario: which windows start, and what their logs must say
# The core project is named in the page's first line (examples/hello_net for
# most Kit recipes). A recipe's project is a copy of the core with files/ laid
# over it, so it is exactly what a reader has after following the page. A core
# page can have a test too; it has no files/ and plays the core as it is.
#
# A core that uses the Box3D authoring addon gets a copy of the addon, and is
# built against BOX3D_NATIVE_LIBRARY when set, else against the library that
# build/build_box3d.sh keeps in the repository's ignored .box3d-cache.
#
#   nix develop --command bash tests/howto/run.sh            # every recipe
#   nix develop --command bash tests/howto/run.sh kit/pickups  # the named ones
#   HOWTO_JOBS=4 ...                                          # recipes played at once (default 3)
#   HOWTO_OUT=/some/dir ...                                   # keep the projects and logs there
#
# Prints HOWTO_OK.
set -uo pipefail

ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
export ODIN_GODOT_ROOT="$ROOT"
HERE="$ROOT/tests/howto"
source "$ROOT/tests/platform.sh"
: "${GODOT:=/Applications/Godot.app/Contents/MacOS/Godot}"
export GODOT

if [[ "${1:-}" != "--one" ]] && ! python3 "$HERE/listings.py"; then
	echo "HOWTO_FAIL: a page's listings disagree with its project"
	exit 1
fi

out="${HOWTO_OUT:-$(mktemp -d)}"
mkdir -p "$out"
export HOWTO_OUT="$out"

# One recipe, start to finish, in its own project directory. Runs as a child
# process (see the loop below) so that recipes can run side by side.
play_recipe() {
	local name="$1" slot="$2"
	local recipe="$HERE/$name" project="$out/${name//\//_}"
	local page="$ROOT/docs/howto/$name.md"
	local base
	base="$(sed -n -E '1s/^<!-- howto: (base|core)=([^ ]*) -->$/\2/p' "$page")"
	if [[ -z "$base" || ! -d "$ROOT/$base" ]]; then
		echo "HOWTO_FAIL $name: the page does not name a core project"
		return 1
	fi

	rm -rf "$project"
	mkdir -p "$project"
	# The core as it is checked in, without its own tests and notes.
	(cd "$ROOT" && git ls-files -- "$base") | while IFS= read -r file; do
		case "$file" in
			*/run.sh | */*_run.sh | */*_test.gd | */README.md | *.uid | */dev/*) continue ;;
		esac
		mkdir -p "$project/$(dirname "${file#"$base"/}")"
		cp "$ROOT/$file" "$project/${file#"$base"/}"
	done
	if [[ ! -f "$project/odin_godot.gdextension" ]]; then
		# A starter template has no manifest of its own; a checkout uses this one.
		cp "$ROOT/examples/survivors/odin_godot.gdextension" "$project/"
	fi
	if [[ -d "$recipe/files" ]]; then
		cp -R "$recipe/files/." "$project/"
	fi
	if grep -q 'res://addons/box3d_authoring/plugin.cfg' "$project/project.godot"; then
		mkdir -p "$project/addons"
		cp -R "$ROOT/addons/box3d_authoring" "$project/addons/"
		if [[ -z "${BOX3D_NATIVE_LIBRARY:-}" ]]; then
			export BOX3D_NATIVE_LIBRARY="$ROOT/.box3d-cache/build/Release/libogb3.${ODIN_GODOT_TEST_LIB_EXT}"
		fi
	fi
	cp "$HERE/${name%%/*}/driver_base.gd" "$project/howto_driver_base.gd"
	# A recipe that is checked without windows (a unit test of rules) has no driver.
	if [[ -f "$recipe/test/driver.gd" ]]; then
		cp "$recipe/test/driver.gd" "$project/howto_driver.gd"
	fi

	if ! bash "$ROOT/build/build_scripts.sh" "$project" >"$project/build.log" 2>&1; then
		cat "$project/build.log"
		echo "HOWTO_FAIL $name: the project does not build"
		return 1
	fi
	export ODIN_SCRIPTS_DLL="$project/bin/libodinscripts.${ODIN_GODOT_TEST_LIB_EXT}"

	HARNESS_PROJ="$project"
	HARNESS_DRIVER="howto_driver.gd"
	HARNESS_LOGS="$project/.runlogs"
	# Each recipe takes ports from its own block, so recipes running side by side never share one.
	HARNESS_PORT_BASE=$((20000 + (slot + RANDOM % 400) * 64))
	source "$ROOT/build/template/test/harness.sh"

	# A fresh project has to be opened once before a headless run finds the extension.
	if ! "$GODOT" --headless --path "$project" --editor --quit-after 120 >"$HARNESS_LOGS/editor.log" 2>&1; then
		cat "$HARNESS_LOGS/editor.log"
		echo "HOWTO_FAIL $name: the editor could not open the project"
		return 1
	fi
	if grep -Eq 'SCRIPT ERROR|ERROR:|leaked at exit|resources still in use' "$HARNESS_LOGS/editor.log"; then
		cat "$HARNESS_LOGS/editor.log"
		echo "HOWTO_FAIL $name: the editor reported an error opening the project"
		return 1
	fi

	HOST_LOG="$HARNESS_LOGS/host.log"
	GUEST_LOG="$HARNESS_LOGS/guest.log"
	source "$HERE/${name%%/*}/acts.sh"
	source "$recipe/test/act.sh"
	harness_act "$name" 3 act
	if harness_verdict "HOWTO_RECIPE" >/dev/null; then
		echo "HOWTO_RECIPE_OK $name"
		return 0
	fi
	echo "--- $name: host log"
	tail -n 30 "$HOST_LOG" 2>/dev/null
	echo "--- $name: guest log"
	tail -n 30 "$GUEST_LOG" 2>/dev/null
	echo "HOWTO_FAIL $name"
	return 1
}

if [[ "${1:-}" == "--one" ]]; then
	play_recipe "$2" "$3"
	exit $?
fi

names=()
if [[ $# -gt 0 ]]; then
	names=("$@")
else
	while IFS= read -r act; do
		recipe="$(dirname "$(dirname "$act")")"
		names+=("${recipe#"$HERE"/}")
	done < <(find "$HERE" -path '*/test/act.sh' | sort)
fi

# Build the Box3D library once, before any recipe that needs it starts.
if [[ -z "${BOX3D_NATIVE_LIBRARY:-}" ]]; then
	for name in "${names[@]}"; do
		base="$(sed -n -E '1s/^<!-- howto: (base|core)=([^ ]*) -->$/\2/p' "$ROOT/docs/howto/$name.md")"
		if grep -qs 'res://addons/box3d_authoring/plugin.cfg' "$ROOT/$base/project.godot"; then
			if ! bash "$ROOT/build/build_box3d.sh" Release "$ROOT/.box3d-cache" >"$out/box3d.log" 2>&1; then
				cat "$out/box3d.log"
				echo "HOWTO_FAIL: the Box3D library does not build"
				exit 1
			fi
			break
		fi
	done
fi

jobs="${HOWTO_JOBS:-3}"
slot=0
for name in "${names[@]}"; do
	slot=$((slot + 1))
	printf '%s %s\n' "$name" "$slot"
done | xargs -n 2 -P "$jobs" bash "${BASH_SOURCE[0]}" --one >"$out/results.log" 2>&1
cat "$out/results.log"

passed=$(grep -c '^HOWTO_RECIPE_OK ' "$out/results.log")
if [[ "$passed" -ne "${#names[@]}" ]] || grep -q '^HOWTO_FAIL' "$out/results.log"; then
	echo "HOWTO_FAIL: $passed of ${#names[@]} recipes passed (projects and logs in $out)"
	exit 1
fi
echo "HOWTO_OK ${#names[@]} recipes"
