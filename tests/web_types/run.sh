#!/usr/bin/env bash
# ----------------------------------------------------------------------------
# Every example's and starter template's Odin script packages type-check for the web.
#
# A project is built for the web as one freestanding_wasm32 module
# (build/build_web.sh). A package can compile natively and still fail there: core:os
# and core:fmt's print family are not declared for that target, `int` is 32 bits,
# and the SQLite storage packages exist on desktop targets only. A package that needs
# such calls keeps them in a pair of files, one for desktop targets and one for the
# others (for example examples/replay_cavecrawl/scripts/online_native.odin and
# online_other.odin), and this check keeps every package buildable that way.
#
# It finds the packages itself: examples/*/scripts, examples/*/modules/*,
# build/template/scripts and build/template/replay/scripts, each one that holds Odin
# source, so a new example is covered without editing this file. For each package it
# runs scriptgen, then `odin check` with the web build's target, define and
# attributes. It fails naming every package that does not pass, with its first
# errors. Generated files it writes into build/template are removed again.
#
# Prints WEB_TYPES_OK. Needs no Godot and no Emscripten. Run inside the Nix dev shell:
#   nix develop --command bash tests/web_types/run.sh
# ----------------------------------------------------------------------------
set -uo pipefail

ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
source "$ROOT/build/common.sh"
work="$(mktemp -d "${TMPDIR:-/tmp}/odin-web-types.XXXXXX")"
odin_gd_cleanup_on_exit "$work"

fail() {
    echo "WEB_TYPES_FAIL: $*"
    exit 1
}

build_scriptgen >"$work/scriptgen-build.log" 2>&1 || {
    tail -n 20 "$work/scriptgen-build.log"
    fail "could not build scriptgen"
}

holds_odin_source() {
    local file

    for file in "$1"/*.odin; do
        [[ -f "$file" && "$file" != *.gen.odin ]] && return 0
    done

    return 1
}

packages=()

for package in "$ROOT"/examples/*/scripts "$ROOT"/examples/*/modules/* "$ROOT/build/template/scripts" \
    "$ROOT/build/template/replay/scripts"; do
    [[ -d "$package" ]] && holds_odin_source "$package" && packages+=("$package")
done

[[ ${#packages[@]} -gt 0 ]] || fail "found no script packages under examples/ and build/template/"

failed=()

for package in "${packages[@]}"; do
    name="${package#"$ROOT"/}"
    log="$work/$(echo "$name" | tr '/' '_')"

    # A scripts package's project is its parent directory; a module's is two above it.
    if [[ "$(basename "$(dirname "$package")")" == modules ]]; then
        project="$(dirname "$(dirname "$package")")"
    else
        project="$(dirname "$package")"
    fi

    # The starter templates are copied into new projects, so the generated files
    # this check adds to them are removed when it exits.
    existing=""

    if [[ "$name" == build/template/* ]]; then
        existing="$(cd "$package" && ls -1 -- *.gen.odin 2>/dev/null)"
    fi

    run_scriptgen "$package" "$project" >"$log.scriptgen" 2>&1
    scriptgen_status=$?

    if [[ "$name" == build/template/* ]]; then
        for generated in "$package"/*.gen.odin; do
            [[ -f "$generated" ]] || continue
            grep -q -x -F "$(basename "$generated")" <<<"$existing" || odin_gd_cleanup_on_exit "$generated"
        done
    fi

    if [[ $scriptgen_status -ne 0 ]]; then
        echo "  FAIL $name (scriptgen)"
        tail -n 10 "$log.scriptgen" | sed 's/^/        /'
        failed+=("$name")
        continue
    fi

    if "$ODIN" check "$package" -collection:godot="$ROOT" -target:freestanding_wasm32 \
        -define:ODIN_GODOT_WEB=true -no-entry-point ${ODIN_GD_ATTRS[@]+"${ODIN_GD_ATTRS[@]}"} \
        >"$log.check" 2>&1; then
        echo "  ok  $name"
    else
        echo "  FAIL $name"

        if grep -q -E 'Error:' "$log.check"; then
            grep -E -m 5 -A 2 'Error:' "$log.check" | sed "s#$ROOT/##; s/^/        /"
        else
            tail -n 10 "$log.check" | sed 's/^/        /'
        fi

        failed+=("$name")
    fi
done

if [[ ${#failed[@]} -gt 0 ]]; then
    fail "${#failed[@]} of ${#packages[@]} packages do not type-check for the web target: ${failed[*]}"
fi

echo "  ok  all ${#packages[@]} script packages type-check for freestanding_wasm32"
echo WEB_TYPES_OK
