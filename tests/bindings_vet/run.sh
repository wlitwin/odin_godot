#!/usr/bin/env bash
# ----------------------------------------------------------------------------
# A game built with Odin's strict vetting flags can call the bindings' generic
# procedures.
#
# The compiler vets a generic procedure's `where` clause in the package that
# calls it, so a clause the style rules reject fails the caller's build even
# when vetting is limited to the caller's own package. The fixture calls the
# checked cast, the checked node lookup and the Variant conversion; it is
# checked natively and for the web with -vet, -vet-style and -vet-semicolon as
# errors.
#
# Prints BINDINGS_VET_OK. Needs no Godot. Run inside the Nix dev shell:
#   nix develop --command bash tests/bindings_vet/run.sh
# ----------------------------------------------------------------------------
set -euo pipefail

ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
FLAGS=(-no-entry-point -collection:godot="$ROOT" -vet -vet-style -vet-semicolon -warnings-as-errors
    -vet-packages:bindings_vet_fixture)

odin check "$ROOT/tests/bindings_vet/fixture" "${FLAGS[@]}"
odin check "$ROOT/tests/bindings_vet/fixture" "${FLAGS[@]}" -target:freestanding_wasm32
echo BINDINGS_VET_OK
