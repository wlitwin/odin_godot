#!/usr/bin/env bash
# ----------------------------------------------------------------------------
# Keep whole-value loads of World-sized values out of Replay games, so their optimized
# builds finish.
#
# Odin compiles a multi-value assignment (`a, b = f()`, `a, b = b, a`) by loading every
# value whole before it stores any. LLVM 18's SROA pass, which every optimized build
# runs, does not finish on a function with several such loads of a frame as large as a
# Replay World: an -o:speed build of replay_scrapyard never completed while two
# framework procedures assigned frames that way. A declaration or a single assignment
# (`x := f()`, `a = b`) copies through memory instead and is fine.
#
# The check compiles each example to unoptimized LLVM IR (seconds, no optimizer) and
# fails on any whole-value load of 16 KiB or more, naming its procedure and source line
# (scan.py). A replay_scrapyard World is 61 KiB; the largest other value any example
# loads whole is under 8 KiB. An optimized build of replay_scrapyard takes about five
# minutes and would only show a stall once one happens; this finds the pattern itself.
#
#   0. In a fixture, the scanner reports a multi-value assignment of a 32 KiB struct and
#      a swap of two, and not the same copies written as a declaration and assignments.
#   1. No example in LARGE_VALUE_LOADS_EXAMPLES (default: every Replay game) loads a
#      value of 16 KiB or more whole. Every scripts and modules package is compiled
#      after scriptgen regenerates it.
#
# Prints LARGE_VALUE_LOADS_OK. Needs no Godot. Run inside the Nix dev shell:
#   nix develop --command bash tests/large_value_loads/run.sh
# ----------------------------------------------------------------------------
set -euo pipefail

ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
HERE="$ROOT/tests/large_value_loads"
source "$ROOT/build/common.sh"
work="$(mktemp -d "${TMPDIR:-/tmp}/odin-large-value-loads.XXXXXX")"
odin_gd_cleanup_on_exit "$work"
THRESHOLD=16384

fail() {
    echo "LARGE_VALUE_LOADS_FAIL: $*"
    exit 1
}

# emit_ir PACKAGE NAME [FLAGS...] — unoptimized IR with source locations in $work/NAME.ll.
emit_ir() {
    local package="$1" name="$2"
    shift 2
    # odin writes the IR file into the working directory, whatever directory -out: names.
    (cd "$work" && "$ODIN" build "$package" -collection:godot="$ROOT" -build-mode:llvm-ir \
        -use-single-module -o:none -debug -no-entry-point -out:"$name.ll" "$@") >"$work/$name.log" 2>&1 || {
        tail -n 20 "$work/$name.log"
        fail "could not compile $package to IR"
    }
}

# ---- 0: the scanner finds the pattern ----
emit_ir "$HERE/fixture" fixture

if python3 "$HERE/scan.py" --threshold "$THRESHOLD" "$work/fixture.ll" >"$work/fixture.txt"; then
    cat "$work/fixture.txt"
    fail "the scanner missed the fixture's multi-value assignments"
fi

grep -q " in assign_together " "$work/fixture.txt" || fail "the scanner missed a multi-value assignment from a call"
grep -q " in swap_together " "$work/fixture.txt" || fail "the scanner missed a swap of two large values"
grep -q "fixture.odin:[0-9]" "$work/fixture.txt" || fail "the scanner reported no source line"

if grep -q " in assign_apart " "$work/fixture.txt"; then
    fail "the scanner reported copies written as a declaration and single assignments"
fi

echo "  ok  the scanner reports multi-value assignments of large values, not single copies"

# ---- 1: the examples ----
build_scriptgen >/dev/null
EXAMPLES="${LARGE_VALUE_LOADS_EXAMPLES:-replay_scrapyard replay_cavecrawl replay_speedball replay_quickdraw replay_claimball replay_slopball replay_slopball3d replay_duel replay_box3d replay_dockyard replay_hello}"

for example in $EXAMPLES; do
    project="$ROOT/examples/$example"
    [[ -d "$project/scripts" ]] || fail "no scripts package in examples/$example"

    for package in "$project/scripts" "$project"/modules/*; do
        [[ -d "$package" ]] || continue
        name="$example-$(basename "$package")"
        run_scriptgen "$package" "$project" >"$work/$name-scriptgen.log" 2>&1 || {
            tail -n 20 "$work/$name-scriptgen.log"
            fail "scriptgen failed for $package"
        }
        emit_ir "$package" "$name" ${ODIN_GD_ATTRS[@]+"${ODIN_GD_ATTRS[@]}"} -define:BOX3D_REQUIRE_DOMAIN=true
        python3 "$HERE/scan.py" --threshold "$THRESHOLD" "$work/$name.ll" ||
            fail "$name loads a value of $THRESHOLD bytes or more whole; assign it on its own or through a pointer"
        rm -f "$work/$name.ll"
        echo "  ok  $name"
    done
done

echo LARGE_VALUE_LOADS_OK
