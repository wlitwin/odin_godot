#!/usr/bin/env bash
# ----------------------------------------------------------------------------
# Dedicated-server test for slopball (ENet, headless). A server with no avatar
# (SLOP_ROLE=serve, which calls kboot.boot_serve) runs a match between two
# clients. The test checks that:
#
#   - the server starts the match as soon as both players are seated; its own
#     infrastructure seat does not count toward SLOP_PEERS,
#   - every screen shows exactly two kickers (kick=2 in SB_BALL): the server
#     spawned none for itself, and clients learn that from the roster,
#   - ball ownership works as usual: the striker client takes over the ball's
#     simulation (SB_BALL_OWNER player=2 on all three screens), its local
#     physics scores the goal, and the server detects it from the stream,
#   - every peer sees the match end (SLOPBALL_DONE three times).
#
# Process handling comes from the template's test harness. Prints SLOPBALL_SERVER_OK.
# ----------------------------------------------------------------------------
set -uo pipefail
ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
source "$ROOT/tests/platform.sh"
PROJ="$ROOT/examples/slopball"

bash "$ROOT/build/build_scripts.sh" "$PROJ" >/dev/null || { echo "SLOPBALL_SERVER_FAIL (build)"; exit 1; }
export ODIN_SCRIPTS_DLL="$PROJ/bin/libodinscripts.${ODIN_GODOT_TEST_LIB_EXT}"

HARNESS_PROJ="$PROJ"
HARNESS_LOGS="$PROJ/.sloplogs"
source "$ROOT/build/template/test/harness.sh"

GODOT="$GODOT" ODIN_GODOT_ROOT="$ROOT" bash "$ROOT/build/import_project.sh" "$PROJ" || exit 1

slop_launch() { # slop_launch <role> <bot> <name> <token> <log> <port>
	local role="$1" bot="$2" name="$3" token="$4" log="$5" port="$6"
	SLOP_ROLE="$role" SLOP_BOT="$bot" SLOP_NAME="$name" SLOP_TOKEN="$token" \
	SLOP_PORT="$port" SLOP_GOALS=1 SLOP_PEERS=2 \
		"$GODOT" --headless --path "$PROJ" >"$log" 2>&1 &
	echo $! >>"$HARNESS_PIDS"
	echo $!
}

server_pitch() {
	local port="$1"
	local vlog="$HARNESS_LOGS/server.log" slog="$HARNESS_LOGS/sv_striker.log" wlog="$HARNESS_LOGS/sv_watcher.log"
	: >"$vlog"; : >"$slog"; : >"$wlog"
	local vp sp wp
	vp=$(slop_launch serve idle referee 9101 "$vlog" "$port")
	harness_ready "$vlog" "SB_SERVING" 8 "$vp" || { echo "  port $port: server never bound"; return 1; }
	sp=$(slop_launch join striker striker 9102 "$slog" "$port")
	harness_ready "$slog" "SB_SEATED me=2" 15 "$sp" || { echo "  striker never seated"; return 1; }
	wp=$(slop_launch join idle watcher 9103 "$wlog" "$port")

	local deadline=$((SECONDS + 40))
	while ((SECONDS < deadline)); do
		if grep -q "SLOPBALL_DONE" "$vlog" && grep -q "SLOPBALL_DONE" "$slog" && grep -q "SLOPBALL_DONE" "$wlog"; then
			break
		fi
		sleep 0.5
	done
	sleep 2
	harness_reap

	expect "$vlog" "SB_SERVING" "server never opened"
	expect "$vlog" "SB_WORLD_UP" "server never spawned the world"
	expect "$slog" "SB_SEATED me=2" "striker not seated as 2"
	expect "$wlog" "SB_SEATED me=3" "watcher not seated as 3"
	# The main dedicated-server check: every screen holds exactly the two client
	# kickers. The server spawned none, and clients know its seat is dedicated
	# from the roster they received when welcomed.
	for l in "$vlog" "$slog" "$wlog"; do
		expect "$l" "SB_BALL.* kick=2 " "kicker count wrong in $(basename "$l") (want kick=2)"
	done
	expect "$vlog" "SB_BALL_OWNER player=2" "server never granted the striker the seat"
	expect "$slog" "SB_BALL_OWNER player=2" "striker never heard it holds the seat"
	expect "$wlog" "SB_BALL_OWNER player=2" "watcher never heard the seat transfer"
	expect "$vlog" "SB_GOAL by=2" "server never saw the goal"
	expect "$vlog" "SB_MATCH winner=2" "no match edge on the server"
	expect "$slog" "SLOPBALL_DONE" "striker never finished"
	expect "$wlog" "SLOPBALL_DONE" "watcher never finished"
	for l in "$vlog" "$slog" "$wlog"; do
		expect_absent "$l" "SCRIPT ERROR|signal 11" "runtime errors in $(basename "$l")"
	done

	if ((!HARNESS_OK)); then
		for l in "$vlog" "$slog" "$wlog"; do
			echo "  ==== $(basename "$l") ===="; tail -n 20 "$l" | sed 's/^/    /'
		done
		return 1
	fi
}

harness_act "the server pitch" 4 server_pitch
if harness_verdict SLOPBALL_SERVER; then
	echo "SLOPBALL_SERVER_OK proved: avatarless dedicated seat (kit-flagged, wire-carried), player-only start gating, client-simulated ball on a server pitch"
	exit 0
fi
exit 1
