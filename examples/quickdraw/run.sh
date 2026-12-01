#!/usr/bin/env bash
# ----------------------------------------------------------------------------
# Solo test for quickdraw. Runs the simulation-lane loop headless as a host
# with no other peers: the host's own clock is the lane's timeline, the orbit
# bot moves and fires through gunner_tick, and the shot is judged through
# lane_rewound (live, since there is no acknowledged view to rewind to).
# Prints QUICKDRAW_SINGLE_OK.
#
#   nix develop --command bash -c 'bash examples/quickdraw/run.sh'
# ----------------------------------------------------------------------------
set -euo pipefail
ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
source "$ROOT/tests/platform.sh"
PROJ="$ROOT/examples/quickdraw"

bash "$ROOT/build/build_scripts.sh" "$PROJ" >/dev/null
export ODIN_SCRIPTS_DLL="$PROJ/bin/libodinscripts.${ODIN_GODOT_TEST_LIB_EXT}"
GODOT="$GODOT" ODIN_GODOT_ROOT="$ROOT" bash "$ROOT/build/import_project.sh" "$PROJ" || exit 1

# ---- (1) editor-open smoke ----
ELOG="$(mktemp)"; trap 'rm -f "$ELOG"' EXIT
set +e
"$GODOT" --editor --headless --path "$PROJ" --quit-after 10 >"$ELOG" 2>&1
set -e
if grep -qE "signal 11|must be overridden|Required virtual" "$ELOG"; then
    echo "QUICKDRAW_SINGLE_FAIL: editor-open smoke logged a crash / missing virtual"
    tail -n 20 "$ELOG"; exit 1
fi
echo "quickdraw: editor-open smoke clean"

# ---- (2) the solo loop: one orbiting bot, shots into empty air, and the
# shop: QD_GOLD gives enough gold for one pair of boots, the bot buys on its
# first frame (a command scheduled on the simulation tick, from the
# authority's own seat), and a second purchase never happens: the gear check
# refuses it locally, and the empty purse would refuse it after that.
SLOG="$(mktemp)"; trap 'rm -f "$ELOG" "$SLOG"' EXIT
set +e
QD_ROLE=solo QD_BOT=orbit QD_TOKEN=901 QD_GOLD=1 \
    "$GODOT" --headless --path "$PROJ" --quit-after 900 >"$SLOG" 2>&1
set -e

ok=1
for want in "QD_HOSTING" "QD_WORLD_UP" "QD_STARTED" "QD_FIRE" "QD_SHOT by=1" \
            "QD_BUY by=1 item=1" "gear=1 gold=0"; do
    grep -q "$want" "$SLOG" || { echo "missing: $want"; ok=0; }
done
if (($(grep -c "QD_BUY by=" "$SLOG" || true) != 1)); then
    echo "quickdraw: the shop sold other than exactly once"; ok=0
fi
if grep -q "gear=0 gold=1" "$SLOG" && ! grep -q "gear=1 gold=0" "$SLOG"; then
    echo "quickdraw: the purse never became boots"; ok=0
fi
if grep -qE "SCRIPT ERROR|signal 11" "$SLOG"; then
    echo "quickdraw: runtime errors in the solo log"; ok=0
fi

if ((ok==1)); then
    echo "QUICKDRAW_SINGLE_OK proved: headless sim-lane loop — tick, world pass, rewound shot, one bought boot, solo"
    exit 0
fi
tail -n 40 "$SLOG"
echo "QUICKDRAW_SINGLE_FAIL"
exit 1
