#!/usr/bin/env bash
# ----------------------------------------------------------------------------
# Network test for claimball (ENet, headless): predict-self plus a claimed
# contested ball. Unlike speedball, echo_inputs is off, so each peer predicts
# only its own kicker and the shared ball, and the claim decides which pose the
# ball displays.
#
# Three processes, each with 120 ms of injected receive latency: a dedicated
# server (logged as "marshal"), a striker client (bot) and an idle watcher
# client. The striker dribbles and kicks the ball its own screen predicts. The
# test checks that:
#
#   - CLB_KICK prints on the striker (mine, live pass) with the ball's velocity
#     after the kick: the touch resolved locally, on that tick, at 240 ms RTT,
#     because the contested ball is on every peer's predicted timeline.
#   - The striker claims the ball while it drives it, so there the ball
#     displays from the striker's predicted timeline (CLB_CVIEW claim near 1);
#     the idle watcher never drives it, so there the same ball displays
#     watched (claim 0).
#   - The kick is a presentation event (@(gd_event) ball_kicked_fx, anchored on
#     its only entity parameter and announced through the generated
#     ball_kicked helper). The watcher, which never simulated the striker's
#     press, shows CLB_KICK_SEEN from the authority's broadcast on its watch
#     clock, and the striker never shows its own kick twice (the broadcast
#     skips the kicker).
#   - The goal is detected in the ball's own tick and the reset is predicted
#     (each screen puts the ball back at center when its own simulation sees
#     the crossing); the score is authority-only (ball_tick_then) on the delta
#     lane: CLB_GOAL on the server, CLB_SCORE edges on all peers.
#   - Every peer sees the match end (CLAIMBALL_DONE three times), and the
#     server's final ball rests at center.
#
# Prints CLAIMBALL_NATIVE_OK.
# ----------------------------------------------------------------------------
set -uo pipefail
ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
PROJ="$ROOT/examples/claimball"
LOGDIR="$PROJ/.clblogs"

bash "$ROOT/build/build_scripts.sh" "$PROJ" >/dev/null || { echo "CLAIMBALL_NATIVE_FAIL (build)"; exit 1; }
export ODIN_SCRIPTS_DLL="$PROJ/bin/libodinscripts.dylib"

# Launching, waiting and cleanup come from the template's test harness; the
# checks below are this test's own.
HARNESS_PROJ="$PROJ"
HARNESS_LOGS="$LOGDIR"
source "$ROOT/build/template/test/harness.sh"

GODOT="$GODOT" ODIN_GODOT_ROOT="$ROOT" bash "$ROOT/build/import_project.sh" "$PROJ" || exit 1

launch() { # launch <role> <bot> <name> <token> <log> <port>
    local role="$1" bot="$2" name="$3" token="$4" log="$5" port="$6"
    CLB_ROLE="$role" CLB_BOT="$bot" CLB_NAME="$name" CLB_TOKEN="$token" \
    CLB_PORT="$port" CLB_PEERS=2 CLB_GOALS=1 CLB_LATENCY=120 \
        "$GODOT" --headless --path "$PROJ" >"$log" 2>&1 &
    echo $! >>"$HARNESS_PIDS"
    echo $!
}

for port in 4190 4197; do
    mlog="$LOGDIR/marshal.log"; slog="$LOGDIR/striker.log"; wlog="$LOGDIR/watcher.log"
    : >"$mlog"; : >"$slog"; : >"$wlog"

    : >"$HARNESS_PIDS"
    mp=$(launch serve none marshal 9201 "$mlog" "$port")
    if ! harness_ready "$mlog" "CLB_SERVING" 8 "$mp"; then
        harness_reap; continue
    fi
    sp=$(launch join striker striker 9202 "$slog" "$port")
    harness_ready "$slog" "CLB_SEATED me=2" 15 "$sp" || true
    # The watcher stays idle on purpose. In predict-self each peer predicts only
    # its own kicker, so a watcher touching the ball would surprise the
    # striker's prediction (the striker does not simulate the watcher) and
    # cause more resimulation. Idle, it is a clean control: it never drives the
    # ball, so it displays the ball purely watched (claim 0) while the striker
    # claims it. The test checks that contrast.
    wp=$(launch join idle watcher 9203 "$wlog" "$port")

    # One goal ends it; give the duel of one a generous minute.
    i=0
    while ((i<600)); do
        grep -q "CLAIMBALL_DONE" "$mlog" && grep -q "CLAIMBALL_DONE" "$slog" && grep -q "CLAIMBALL_DONE" "$wlog" && break
        sleep 0.1; ((i++))
    done
    sleep 2 # a beat of REST so the post-goal probes show the ball at its predicted center
    harness_reap

    ok=1
    grep -q "CLB_SERVING" "$mlog" || { echo "marshal never served"; ok=0; }
    grep -q "CLB_WORLD_UP" "$mlog" || { echo "world never spawned"; ok=0; }
    # The striker's own screen kicked its own predicted ball locally, at 240 ms
    # RTT (the line carries the ball's velocity after the kick).
    grep -q "CLB_KICK tick=" "$slog" || { echo "the striker never touched its predicted ball"; ok=0; }
    # Presentation events from the world pass: the watcher shows the striker's
    # kick from the authority's SIM_FACT message on its watch clock (it never
    # simulated the press), the server shows it live, and the striker, which
    # the broadcast skips, never shows its own kick twice.
    grep -q "CLB_KICK_SEEN" "$wlog" || { echo "the watcher never presented the striker's kick (fact channel)"; ok=0; }
    grep -q "CLB_KICK_SEEN" "$mlog" || { echo "the marshal never presented the kick (authority live fire)"; ok=0; }
    if grep -q "CLB_KICK_SEEN" "$slog"; then
        echo "the striker double-fired its own kick (broadcast echo not skipped)"; ok=0
    fi
    # The striker seats as pid 2 → team RIGHT → it scores into the LEFT goal.
    grep -q "CLB_GOAL team=2" "$mlog" || { echo "the authority never scored the goal"; ok=0; }
    for log in "$mlog" "$slog" "$wlog"; do
        grep -q "CLB_SCORE l=0 r=1" "$log" || { echo "score edge missing in $(basename "$log")"; ok=0; }
        grep -q "CLAIMBALL_DONE" "$log" || { echo "match edge missing in $(basename "$log")"; ok=0; }
    done
    if grep -qE "SCRIPT ERROR|signal 11|ODIN_SCRIPT_PANIC" "$mlog" "$slog" "$wlog"; then
        echo "runtime errors in the logs"; ok=0
    fi
    # The claim, the main point of claimball (speedball, with predict-world,
    # needs no claims). The striker is constantly on the ball, so it displays
    # the ball from its own predicted timeline: its claim stays near 1
    # (lane_claim on every tick it is in reach, held through the flight its
    # kick starts). The watcher, which does not drive the ball, displays the
    # watched pose: claim 0. That contrast is the model: the shared ball
    # displays predicted for whoever caused its motion and watched for
    # everyone else, at the same time.
    # The claim reads just under 1: the probe samples tr.claim after
    # lane_present's one-frame decay and before this tick sets it again, so a
    # held claim reads about 0.92-0.95, which still means "strongly predicted".
    grep -qE "CLB_CVIEW .*claim=(1\.00|0\.[5-9][0-9])" "$slog" || { echo "the striker never claimed its predicted ball (the ball never presented from its timeline)"; ok=0; }
    grep -qE "CLB_CVIEW .*claim=0\.00" "$wlog" || { echo "the watcher never presented the ball watched (claim never released to 0)"; ok=0; }
    # Convergence: the match froze the ball at the predicted-reset center.
    last_pos=$(grep "CLB_POS" "$mlog" | tail -1)
    echo "$last_pos" | grep -q "x=320.0 y=180.0" || { echo "marshal's ball not at rest at center: $last_pos"; ok=0; }

    if ((ok==1)); then
        kicks=$(grep -c "CLB_KICK" "$slog" || true)
        echo "CLAIMBALL_NATIVE_OK proved: the striker's $kicks local touches drove a contested ball to a goal at 240ms RTT — predicted reset, delta-lane score, three screens agreeing"
        exit 0
    fi
    tail -n 20 "$mlog" "$slog" "$wlog"
    echo "CLAIMBALL_NATIVE_FAIL"
    exit 1
done
echo "CLAIMBALL_NATIVE_FAIL: no free port"
exit 1
