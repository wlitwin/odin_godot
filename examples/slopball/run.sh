#!/usr/bin/env bash
# ----------------------------------------------------------------------------
# Solo test for slopball. Runs the physics game headless as a host with no
# other peers and checks the whole loop: the RigidBody2D ball (play.Puppet),
# the CharacterBody2D striker moved by move_and_slide, a kick, a goal detected
# from the replicated pose, and the end of the match. Prints SLOPBALL_SINGLE_OK.
#
#   nix develop --command bash -c 'bash examples/slopball/run.sh'
# ----------------------------------------------------------------------------
set -euo pipefail
ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
source "$ROOT/tests/platform.sh"
PROJ="$ROOT/examples/slopball"

bash "$ROOT/build/build_scripts.sh" "$PROJ" >/dev/null
export ODIN_SCRIPTS_DLL="$PROJ/bin/libodinscripts.${ODIN_GODOT_TEST_LIB_EXT}"
GODOT="$GODOT" ODIN_GODOT_ROOT="$ROOT" bash "$ROOT/build/import_project.sh" "$PROJ" || exit 1

# ---- (1) editor smoke test: opening the project must not crash or report a missing virtual ----
ELOG="$(mktemp)"; trap 'rm -f "$ELOG"' EXIT
set +e
"$GODOT" --editor --headless --path "$PROJ" --quit-after 10 >"$ELOG" 2>&1
set -e
if grep -qE "signal 11|must be overridden|Required virtual" "$ELOG"; then
    echo "SLOPBALL_SINGLE_FAIL: editor-open smoke logged a crash / missing virtual"
    tail -n 20 "$ELOG"; exit 1
fi
echo "slopball: editor-open smoke clean"

# ---- (2) the solo loop: striker bot vs an empty pitch, first goal ends it ----
SLOG="$(mktemp)"; trap 'rm -f "$ELOG" "$SLOG"' EXIT
set +e
SLOP_ROLE=solo SLOP_BOT=striker SLOP_GOALS=1 SLOP_TOKEN=901 \
    "$GODOT" --headless --path "$PROJ" --quit-after 3000 >"$SLOG" 2>&1
set -e

ok=1
for want in "SB_HOSTING" "SB_WORLD_UP" "SB_STARTED" "SB_KICK" "SB_GOAL by=1" "SB_MATCH winner=1" "SLOPBALL_DONE"; do
    grep -q "$want" "$SLOG" || { echo "missing: $want"; ok=0; }
done
if grep -qE "SCRIPT ERROR|signal 11" "$SLOG"; then
    echo "slopball: runtime errors in the solo log"; ok=0
fi


if ((ok==1)); then
    echo "SLOPBALL_SINGLE_OK proved: headless RigidBody2D ball + move_and_slide striker, kick -> goal -> match, solo"
    exit 0
fi
tail -n 40 "$SLOG"
echo "SLOPBALL_SINGLE_FAIL"
exit 1
