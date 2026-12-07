#!/usr/bin/env bash
# ----------------------------------------------------------------------------
# HELLO_SIM: the simulation quickstart example's test — two headless windows
# under 120ms injected latency. Both squares start at the scene's spawn points,
# the guest's own square moves within half a second of the press (client
# prediction; an unpredicted square would still be waiting on the server's
# reply), the host's walk arrives on the delayed, interpolated view, and every
# square's node stands at its replicated position on every frame. A third act
# runs a dedicated authority (`serve`) with two players and a spectator
# (`watch`), and a fourth plays alone (`solo`). Roles come from the HELLO_ROLE
# launch setting. The walks start a second after both squares are up, so the
# walk each authority applies comes from the inputs it receives during the
# walk. The windows that joined quit first; the host and the dedicated server
# outlive them and play on without an engine error. Prints HELLO_SIM_OK.
#   nix develop --command bash -c 'bash examples/hello_sim/run.sh'
# ----------------------------------------------------------------------------
set -uo pipefail

ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
source "$ROOT/tests/platform.sh"
PROJ="${HELLO_SIM_PROJECT:-$ROOT/examples/hello_sim}"

if ! bash "$ROOT/build/build_scripts.sh" "$PROJ"; then
	echo "HELLO_SIM_FAIL: script build failed"
	exit 1
fi
export ODIN_SCRIPTS_DLL="$PROJ/bin/libodinscripts.${ODIN_GODOT_TEST_LIB_EXT}"

HARNESS_PROJ="$PROJ"
HARNESS_DRIVER="hello_test.gd"
source "$ROOT/build/template/test/harness.sh"

if ! "$GODOT" --headless --path "$PROJ" --editor --quit-after 120 >"$HARNESS_LOGS/editor.log" 2>&1; then
	cat "$HARNESS_LOGS/editor.log"
	exit 1
fi
if grep -Eq 'SCRIPT ERROR|ERROR:|leaked at exit|resources still in use' "$HARNESS_LOGS/editor.log"; then
	cat "$HARNESS_LOGS/editor.log"
	exit 1
fi

two_windows() {
	local port="$1"
	local hlog="$HARNESS_LOGS/host.log" glog="$HARNESS_LOGS/guest.log"
	: >"$hlog"; : >"$glog"
	local hp gp
	hp=$(harness_launch host "$hlog" HELLO_ROLE=host HELLO_PORT="$port" HELLO_LATENCY=120)
	harness_ready "$hlog" "HELLO_STARTED" 10 "$hp" || { echo "  port $port: host never started"; return 1; }
	gp=$(harness_launch guest "$glog" HELLO_ROLE=join HELLO_PORT="$port" HELLO_LATENCY=120 HELLO_TOKEN=hello-guest)
	harness_wait_all 45 "$hp" "$gp"

	expect "$hlog" "HELLO_SEATED me=1" "the host never held a seat"
	expect "$glog" "HELLO_SEATED me=2" "the guest was never seated"
	expect "$hlog" "HELLO_LOBBY_HIDDEN_OK" "the host's lobby stayed up during play"
	expect "$glog" "HELLO_LOBBY_HIDDEN_OK" "the guest's lobby stayed up during play"
	expect "$hlog" "HELLO_TWO_UP me=1" "the host never saw both squares"
	expect "$glog" "HELLO_TWO_UP" "the guest never saw both squares"
	expect "$hlog" "HELLO_VARIANTS_OK" "host did not create both scene variants"
	expect "$glog" "HELLO_VARIANTS_OK" "guest did not receive both scene variants"
	expect "$hlog" "HELLO_SPAWN_POINTS_OK" "the host's squares did not start at the spawn points"
	expect "$glog" "HELLO_SPAWN_POINTS_OK" "the guest's squares did not start at the spawn points"
	expect "$hlog" "HELLO_NODES_FOLLOW_OK frames=[1-9]" "the host's square nodes did not follow their positions"
	expect "$glog" "HELLO_NODES_FOLLOW_OK frames=[1-9]" "the guest's square nodes did not follow their positions"
	# What the simulation lane adds: the guest's own square moves at once (predicted)...
	expect "$glog" "HELLO_PREDICTED d=([4-9][0-9]|[0-9]{3,})" "the guest's own square was not predicted"
	# ...and the host's walk still arrives over the network (on the delayed, interpolated view).
	expect "$glog" "HELLO_SAW_WALK x=[0-9]+ d=([6-9][0-9]|[0-9]{3,})" "the host's walk never arrived on the guest's screen"
	# The guest quits first and the host plays on without it.
	expect "$hlog" "HELLO_PEERS_LEFT" "the host never saw its guest leave"
	expect "$hlog" "HELLO_PLAYED_ON d=([4-9][0-9]|[0-9]{3,})" "the host's square stopped after its guest left"
	expect "$hlog" "HOST_DONE" "host did not finish"
	expect "$glog" "GUEST_DONE" "guest did not finish"
	if grep -Eq 'SCRIPT ERROR|ERROR:|leaked at exit|resources still in use' "$hlog" "$glog"; then
		echo "  FAIL: runtime errors or retained resources"
		HARNESS_OK=0
	fi

	if ((!HARNESS_OK)); then
		echo "  --- host ---"; tail -n 10 "$hlog" | sed 's/^/    /'
		echo "  --- guest ---"; tail -n 10 "$glog" | sed 's/^/    /'
		return 1
	fi
}

# A DEDICATED AUTHORITY: HELLO_ROLE=serve runs the server with no square of its
# own and the .Dedicated_Competitive profile; two players join it. Each player
# gets a square as it arrives (the default late join), so the server sees two
# squares, one of each scene variant, and each player still predicts its own.
# A spectator (HELLO_ROLE=watch) is seated before the players, so it holds
# seat 2 and the players seats 3 and 4: it sees both squares and their walk,
# and the server gives it no square. The server's input window is the
# dedicated profile's: the players' walks only arrive if the authority keeps
# accepting the inputs they send after joining. The players and the spectator
# quit first, the two players at about the same moment, and the server keeps
# running until all of them are gone.
dedicated() {
	local port="$1"
	local slog="$HARNESS_LOGS/server.log" alog="$HARNESS_LOGS/player_a.log" blog="$HARNESS_LOGS/player_b.log"
	local wlog="$HARNESS_LOGS/watcher.log"
	: >"$slog"; : >"$alog"; : >"$blog"; : >"$wlog"
	local sp ap bp wp
	sp=$(harness_launch server "$slog" HELLO_ROLE=serve HELLO_PORT="$port" HELLO_LATENCY=120)
	harness_ready "$slog" "HELLO_SEATED me=1" 10 "$sp" || { echo "  port $port: the server never started"; return 1; }
	wp=$(harness_launch watcher "$wlog" HELLO_ROLE=watch HELLO_PORT="$port" HELLO_LATENCY=120 HELLO_TOKEN=hello-watcher)
	harness_ready "$wlog" "HELLO_SEATED me=2" 10 "$wp" || { echo "  the spectator was never seated"; return 1; }
	ap=$(harness_launch player "$alog" HELLO_ROLE=join HELLO_PORT="$port" HELLO_LATENCY=120 HELLO_TOKEN=hello-player-a)
	bp=$(harness_launch player "$blog" HELLO_ROLE=join HELLO_PORT="$port" HELLO_LATENCY=120 HELLO_TOKEN=hello-player-b)
	harness_wait_all 45 "$sp" "$ap" "$bp" "$wp"

	expect "$slog" "HELLO_STARTED" "the server never started the game"
	expect "$slog" "HELLO_VARIANTS_OK" "the server did not create both scene variants"
	expect "$slog" "HELLO_TWO_UP me=0" "the server saw a square of its own, or not both players'"
	expect "$slog" "HELLO_SPAWN_POINTS_OK" "the server's squares did not start at the spawn points"
	expect "$slog" "HELLO_NODES_FOLLOW_OK frames=[1-9]" "the server's square nodes did not follow their positions"
	expect "$slog" "HELLO_PEERS_LEFT" "the server never saw its players and spectator leave"
	expect "$slog" "SERVER_DONE" "the server did not finish"
	for log in "$alog" "$blog"; do
		expect "$log" "HELLO_SEATED me=[34]" "a player was never seated"
		expect "$log" "HELLO_SPAWN_POINTS_OK" "a player's squares did not start at the spawn points"
		expect "$log" "HELLO_NODES_FOLLOW_OK frames=[1-9]" "a player's square nodes did not follow their positions"
		expect "$log" "HELLO_PREDICTED d=([4-9][0-9]|[0-9]{3,})" "a player's own square was not predicted"
		expect "$log" "HELLO_SAW_WALK x=[0-9]+ d=([6-9][0-9]|[0-9]{3,})" "a player never saw the other's walk"
		expect "$log" "PLAYER_DONE" "a player did not finish"
	done
	expect "$wlog" "HELLO_SQUARES_UP count=2 mine=0" "the spectator did not see both squares, or got one of its own"
	expect "$wlog" "HELLO_LOBBY_HIDDEN_OK" "the spectator's lobby stayed up during play"
	expect "$wlog" "HELLO_WATCHED_WALK d=([4-9][0-9]|[0-9]{3,})" "the players' walk never reached the spectator"
	expect "$wlog" "HELLO_NODES_FOLLOW_OK frames=[1-9]" "the spectator's square nodes did not follow their positions"
	expect "$wlog" "WATCHER_DONE" "the spectator did not finish"
	if grep -Eq 'SCRIPT ERROR|ERROR:|leaked at exit|resources still in use' "$slog" "$alog" "$blog" "$wlog"; then
		echo "  FAIL: runtime errors or retained resources"
		HARNESS_OK=0
	fi

	if ((!HARNESS_OK)); then
		echo "  --- server ---"; tail -n 10 "$slog" | sed 's/^/    /'
		echo "  --- player a ---"; tail -n 10 "$alog" | sed 's/^/    /'
		echo "  --- player b ---"; tail -n 10 "$blog" | sed 's/^/    /'
		echo "  --- spectator ---"; tail -n 10 "$wlog" | sed 's/^/    /'
		return 1
	fi
}

# PLAYING ALONE: HELLO_ROLE=solo plays with no network. The one square starts at
# the first spawn point and moves when a key goes down.
solo() {
	local log="$HARNESS_LOGS/solo.log"
	: >"$log"
	local op
	op=$(harness_launch solo "$log" HELLO_ROLE=solo HELLO_TOKEN=hello-solo)
	harness_wait_all 30 "$op"

	expect "$log" "HELLO_SEATED me=1" "the solo window never held a seat"
	expect "$log" "HELLO_STARTED" "the solo game never started"
	expect "$log" "HELLO_SPAWN_POINTS_OK" "the solo square did not start at the first spawn point"
	expect "$log" "HELLO_LOBBY_HIDDEN_OK" "the solo window's lobby stayed up during play"
	expect "$log" "HELLO_SQUARES_UP count=1 mine=1" "the solo window did not get its one square"
	expect "$log" "HELLO_SOLO_WALKED d=([4-9][0-9]|[0-9]{3,})" "the solo square did not move"
	expect "$log" "HELLO_NODES_FOLLOW_OK frames=[1-9]" "the solo square's node did not follow its position"
	expect "$log" "SOLO_DONE" "the solo window did not finish"
	if grep -Eq 'SCRIPT ERROR|ERROR:|leaked at exit|resources still in use' "$log"; then
		echo "  FAIL: runtime errors or retained resources"
		HARNESS_OK=0
	fi

	if ((!HARNESS_OK)); then
		echo "  --- solo ---"; tail -n 10 "$log" | sed 's/^/    /'
		return 1
	fi
}

scene_lifecycle() {
	local log="$HARNESS_LOGS/scene_exit.log"
	if ! bash "$ROOT/tests/kitboot/scene_exit.sh" hello_sim "$1" >"$log" 2>&1; then
		tail -35 "$log"
		return 1
	fi
}

# HOST LOST: the host's process is killed while a guest plays, and Kit returns
# the guest to a lobby it can host from again, with the simulation lane set up
# for the new run (tests/kitboot/host_lost.sh).
source "$ROOT/tests/kitboot/host_lost.sh"

harness_act "scene lifecycle" 1 scene_lifecycle || exit 1
harness_act "two predicted windows" 1 two_windows || exit 1
harness_act "host lost" 1 host_lost || exit 1
harness_act "dedicated authority" 1 dedicated || exit 1
harness_act "solo" 1 solo || exit 1
harness_verdict HELLO_SIM
