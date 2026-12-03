#!/usr/bin/env bash
# ----------------------------------------------------------------------------
# Network test for speedball (ENet, headless): a contested ball predicted on
# every peer.
#
# Three processes, each with 120 ms of injected receive latency: a dedicated
# server (logged as "marshal"), a striker client (bot) and a watcher client
# that runs the spiker bot. The striker dribbles and kicks the ball its own
# screen predicts. The test checks that:
#
#   - SPB_KICK prints on the striker (mine, live pass) with the ball's velocity
#     after the kick: the touch resolved locally, on that tick, at 240 ms RTT,
#     because the contested ball is on every peer's predicted timeline.
#   - The kick is a presentation event (@(gd_event) ball_kicked_fx, anchored on
#     its only entity parameter and announced through the generated
#     ball_kicked helper). The watcher, which never simulated the striker's
#     press, shows SPB_KICK_SEEN from the authority's broadcast on its watch
#     clock, and the striker never shows its own kick twice (the broadcast
#     skips the kicker).
#   - The goal is detected in the ball's own tick and the reset is predicted
#     (each screen puts the ball back at center when its own simulation sees
#     the crossing); the score is authority-only (ball_tick_then) on the delta
#     lane: SPB_GOAL on the server, SPB_SCORE edges on all peers.
#   - Every peer sees the match end (SPEEDBALL_DONE three times), and the
#     server's final ball rests at center.
#
# Prints SPEEDBALL_NATIVE_OK.
# ----------------------------------------------------------------------------
set -uo pipefail
ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
source "$ROOT/tests/platform.sh"
PROJ="$ROOT/examples/speedball"
LOGDIR="$PROJ/.spblogs"

bash "$ROOT/build/build_scripts.sh" "$PROJ" >/dev/null || { echo "SPEEDBALL_NATIVE_FAIL (build)"; exit 1; }
export ODIN_SCRIPTS_DLL="$PROJ/bin/libodinscripts.${ODIN_GODOT_TEST_LIB_EXT}"

# Launching, waiting and cleanup come from the template's test harness; the
# checks below are this test's own.
HARNESS_PROJ="$PROJ"
HARNESS_LOGS="$LOGDIR"
source "$ROOT/build/template/test/harness.sh"

GODOT="$GODOT" ODIN_GODOT_ROOT="$ROOT" bash "$ROOT/build/import_project.sh" "$PROJ" || exit 1

launch() { # launch <role> <bot> <name> <token> <log> <port>
    local role="$1" bot="$2" name="$3" token="$4" log="$5" port="$6"
    SPB_ROLE="$role" SPB_BOT="$bot" SPB_NAME="$name" SPB_TOKEN="$token" \
    SPB_PORT="$port" SPB_PEERS=2 SPB_GOALS=1 SPB_LATENCY=120 \
        "$GODOT" --headless --path "$PROJ" >"$log" 2>&1 &
    echo $! >>"$HARNESS_PIDS"
    echo $!
}

for port in 4190 4197; do
    mlog="$LOGDIR/marshal.log"; slog="$LOGDIR/striker.log"; wlog="$LOGDIR/watcher.log"
    : >"$mlog"; : >"$slog"; : >"$wlog"

    : >"$HARNESS_PIDS"
    mp=$(launch serve none marshal 9201 "$mlog" "$port")
    if ! harness_ready "$mlog" "SPB_SERVING" 8 "$mp"; then
        harness_reap; continue
    fi
    sp=$(launch join striker striker 9202 "$slog" "$port")
    harness_ready "$slog" "SPB_SEATED me=2" 15 "$sp" || true
    wp=$(launch join spiker watcher 9203 "$wlog" "$port")

    # One goal ends it; give the duel of one a generous minute.
    i=0
    while ((i<600)); do
        grep -q "SPEEDBALL_DONE" "$mlog" && grep -q "SPEEDBALL_DONE" "$slog" && grep -q "SPEEDBALL_DONE" "$wlog" && break
        sleep 0.1; ((i++))
    done
    sleep 2 # a beat of REST so the post-goal probes show the ball at its predicted center
    harness_reap

    ok=1
    grep -q "SPB_SERVING" "$mlog" || { echo "marshal never served"; ok=0; }
    grep -q "SPB_WORLD_UP" "$mlog" || { echo "world never spawned"; ok=0; }
    # The striker's own screen kicked its own predicted ball locally, at 240 ms
    # RTT (the line carries the ball's velocity after the kick).
    grep -q "SPB_KICK tick=" "$slog" || { echo "the striker never touched its predicted ball"; ok=0; }
    # Presentation events from the world pass: the watcher shows the striker's
    # kick from the authority's SIM_FACT message on its watch clock (it never
    # simulated the press), the server shows it live, and the striker, which
    # the broadcast skips, never shows its own kick twice.
    grep -q "SPB_KICK_SEEN" "$wlog" || { echo "the watcher never presented the striker's kick (fact channel)"; ok=0; }
    grep -q "SPB_KICK_SEEN" "$mlog" || { echo "the marshal never presented the kick (authority live fire)"; ok=0; }
    if grep -q "SPB_KICK_SEEN" "$slog"; then
        echo "the striker double-fired its own kick (broadcast echo not skipped)"; ok=0
    fi
    # The striker seats as pid 2 → team RIGHT → it scores into the LEFT goal.
    grep -q "SPB_GOAL team=2" "$mlog" || { echo "the authority never scored the goal"; ok=0; }
    for log in "$mlog" "$slog" "$wlog"; do
        grep -q "SPB_SCORE l=0 r=1" "$log" || { echo "score edge missing in $(basename "$log")"; ok=0; }
        grep -q "SPEEDBALL_DONE" "$log" || { echo "match edge missing in $(basename "$log")"; ok=0; }
    done
    # The spike: a command on the contested ball sent from the watcher's seat
    # (the ball has no player owner, so the command is open to any seat). Its
    # burst of two queues on the client and both execute on the authority; the
    # ball reacts on the watcher's own screen within a couple of ticks, while a
    # round trip takes about 15.
    grep -q "SPB_SPIKE_SENT" "$wlog" || { echo "the spiker never spiked"; ok=0; }
    grep -q "SPB_SPIKE_LOCAL" "$wlog" || { echo "the spike never moved the spiker's own ball"; ok=0; }
    spikes=$(grep -c "SPB_SPIKE by=3" "$mlog" || true)
    if [ "$spikes" != "2" ]; then
        echo "the burst landed $spikes times on the marshal (want exactly 2)"; ok=0
    fi
    SSENT=$(grep -m1 "SPB_SPIKE_SENT" "$wlog" | sed 's/.*tick=//')
    SWORN=$(grep -m1 "SPB_SPIKE_LOCAL" "$wlog" | sed 's/.*tick=//')
    if [ -n "$SSENT" ] && [ -n "$SWORN" ] && ((SWORN - SSENT > 4)); then
        echo "the spike waited on the wire (sent $SSENT, moved $SWORN) — speculation is broken"; ok=0
    fi
    if grep -qE "SCRIPT ERROR|signal 11|ODIN_SCRIPT_PANIC" "$mlog" "$slog" "$wlog"; then
        echo "runtime errors in the logs"; ok=0
    fi
    # Convergence: the match froze the ball at the predicted-reset center.
    last_pos=$(grep "SPB_POS" "$mlog" | tail -1)
    echo "$last_pos" | grep -q "x=320.0 y=180.0" || { echo "marshal's ball not at rest at center: $last_pos"; ok=0; }

    if ((ok==1)); then
        kicks=$(grep -c "SPB_KICK" "$slog" || true)
        echo "SPEEDBALL_NATIVE_OK proved: the striker's $kicks local touches drove a contested ball to a goal at 240ms RTT — predicted reset, delta-lane score, three screens agreeing"
        exit 0
    fi
    tail -n 20 "$mlog" "$slog" "$wlog"
    echo "SPEEDBALL_NATIVE_ATTEMPT_FAIL port=$port — retrying on another port"
done
echo "SPEEDBALL_NATIVE_FAIL: all match attempts failed"
exit 1
