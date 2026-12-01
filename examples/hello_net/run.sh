#!/usr/bin/env bash
# ----------------------------------------------------------------------------
# HELLO_NET: the quickstart example's test — two headless windows under 120ms
# injected latency; both squares start at the scene's spawn points, the host
# walks, the guest watches the walk arrive over the network, and every square's
# node stands at its replicated position on every frame. Roles come from the
# HELLO_ROLE launch setting, and the driver (hello_test.gd) reads the game
# through generated test probes. Prints HELLO_NET_OK.
#   nix develop --command bash -c 'bash examples/hello_net/run.sh'
# ----------------------------------------------------------------------------
set -uo pipefail

ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
source "$ROOT/tests/platform.sh"
PROJ="$ROOT/examples/hello_net"

if ! bash "$ROOT/build/build_scripts.sh" "$PROJ"; then
	echo "HELLO_NET_FAIL: script build failed"
	exit 1
fi
export ODIN_SCRIPTS_DLL="$PROJ/bin/libodinscripts.${ODIN_GODOT_TEST_LIB_EXT}"

FSLP_PROJ="$PROJ"
FSLP_DRIVER="hello_test.gd"
source "$ROOT/build/template/test/harness.sh"

# Use ordinary editor startup. Fast --import shutdown currently races Godot's
# deferred extension documentation; never hide an importer failure here.
if ! "$GODOT" --headless --path "$PROJ" --editor --quit-after 120 >"$FSLP_LOGS/editor.log" 2>&1; then
	cat "$FSLP_LOGS/editor.log"
	exit 1
fi
if grep -Eq 'SCRIPT ERROR|ERROR:|leaked at exit|resources still in use' "$FSLP_LOGS/editor.log"; then
	cat "$FSLP_LOGS/editor.log"
	exit 1
fi

two_windows() {
	local port="$1"
	local hlog="$FSLP_LOGS/host.log" glog="$FSLP_LOGS/guest.log"
	: >"$hlog"; : >"$glog"
	local hp gp
	hp=$(fslp_launch host "$hlog" HELLO_ROLE=host HELLO_PORT="$port" HELLO_LATENCY=120)
	fslp_ready "$hlog" "HELLO_STARTED" 10 "$hp" || { echo "  port $port: host never started"; return 1; }
	gp=$(fslp_launch guest "$glog" HELLO_ROLE=join HELLO_PORT="$port" HELLO_LATENCY=120 HELLO_TOKEN=hello-guest)
	fslp_wait_all 45 "$hp" "$gp"

	expect "$hlog" "HELLO_SEATED me=1" "the host never held a seat"
	expect "$glog" "HELLO_SEATED me=2" "the guest was never seated"
	expect "$hlog" "HELLO_TWO_UP me=1" "the host never saw both squares"
	expect "$glog" "HELLO_TWO_UP" "the guest never saw both squares"
	expect "$hlog" "HELLO_BORN_PRESENTATION_OK" "host birth presentation was incomplete"
	expect "$glog" "HELLO_BORN_PRESENTATION_OK" "guest birth presentation was incomplete"
	expect "$hlog" "HELLO_SPAWN_POINTS_OK" "the host's squares did not start at the spawn points"
	expect "$glog" "HELLO_SPAWN_POINTS_OK" "the guest's squares did not start at the spawn points"
	expect "$hlog" "HELLO_LOBBY_HIDDEN_OK" "the host's lobby stayed up during play"
	expect "$glog" "HELLO_LOBBY_HIDDEN_OK" "the guest's lobby stayed up during play"
	expect "$hlog" "HELLO_WALKED" "the host never walked"
	expect "$glog" "HELLO_SAW_WALK d=([6-9][0-9]|[0-9]{3,})" "the walk never crossed the wire"
	expect "$hlog" "HELLO_NODES_FOLLOW_OK frames=[1-9]" "the host's square nodes did not follow their positions"
	expect "$glog" "HELLO_NODES_FOLLOW_OK frames=[1-9]" "the guest's square nodes did not follow their positions"
	expect "$hlog" "HOST_DONE" "host did not finish"
	expect "$glog" "GUEST_DONE" "guest did not finish"
	if grep -Eq 'SCRIPT ERROR|ERROR:|leaked at exit|resources still in use' "$hlog" "$glog"; then
		echo "  FAIL: runtime errors or retained resources"
		FSLP_OK=0
	fi

	if ((!FSLP_OK)); then
		echo "  --- host ---"; tail -n 10 "$hlog" | sed 's/^/    /'
		echo "  --- guest ---"; tail -n 10 "$glog" | sed 's/^/    /'
		return 1
	fi
}

# JOIN BY CODE: the same two windows, but the guest joins with the host's
# four-letter code instead of an address. The relay (the same signaling server
# the browser build uses, in native room mode) answers with the host's endpoint
# and the join proceeds as plain ENet. Both windows get the relay through the
# HELLO_RELAY launch setting and the guest gets the code through HELLO_CODE,
# the same value a player would type into the lobby's code field. Needs node
# for the relay; skipped without it.
join_by_code() {
	local port="$1"
	local sigport=$((port + 7))
	node "$ROOT/tests/webrtc/signal_server.mjs" "$sigport" >"$FSLP_LOGS/signal.log" 2>&1 &
	local sigpid=$!
	fslp_ready "$FSLP_LOGS/signal.log" "signal: listening" 10 "$sigpid" || { kill "$sigpid" 2>/dev/null; echo "  the relay never listened"; return 1; }
	local relay="ws://127.0.0.1:$sigport/rtc"
	local hlog="$FSLP_LOGS/chost.log" glog="$FSLP_LOGS/cguest.log"
	: >"$hlog"; : >"$glog"
	local hp gp code
	hp=$(fslp_launch host "$hlog" HELLO_ROLE=host HELLO_PORT="$port" HELLO_RELAY="$relay" HELLO_LATENCY=120)
	if ! fslp_ready "$hlog" "HELLO_CODE room=" 15 "$hp"; then
		kill "$sigpid" 2>/dev/null
		echo "  the code never minted"; return 1
	fi
	code=$(grep -m1 -oE "HELLO_CODE room=[A-Z0-9]+" "$hlog" | cut -d= -f2)
	# The guest's address setting is a reserved, unroutable one (TEST-NET-1)
	# and it has no port setting, so seating at all proves the relay resolved
	# the code to the host's real endpoint.
	gp=$(fslp_launch guest "$glog" HELLO_ROLE=join HELLO_CODE="$code" HELLO_RELAY="$relay" HELLO_ADDRESS=192.0.2.1 HELLO_LATENCY=120 HELLO_TOKEN=hello-code-guest)
	fslp_wait_all 45 "$hp" "$gp"
	kill "$sigpid" 2>/dev/null

	expect "$glog" "HELLO_SEATED me=2" "the code-joiner was never seated"
	expect "$glog" "HELLO_BORN_PRESENTATION_OK" "code-joiner birth presentation was incomplete"
	expect "$glog" "HELLO_SPAWN_POINTS_OK" "the code-joiner's squares did not start at the spawn points"
	expect "$glog" "HELLO_NODES_FOLLOW_OK frames=[1-9]" "the code-joiner's square nodes did not follow their positions"
	expect "$glog" "HELLO_SAW_WALK d=([6-9][0-9]|[0-9]{3,})" "the walk never crossed the code-brokered wire"
	expect "$hlog" "HOST_DONE" "coded host did not finish"
	expect "$glog" "GUEST_DONE" "code-joiner did not finish"
	if grep -Eq 'SCRIPT ERROR|ERROR:|leaked at exit|resources still in use' "$hlog" "$glog"; then
		echo "  FAIL: runtime errors or retained resources"
		FSLP_OK=0
	fi

	if ((!FSLP_OK)); then
		echo "  --- signal ---"; tail -n 6 "$FSLP_LOGS/signal.log" | sed 's/^/    /'
		echo "  --- host ---"; tail -n 10 "$hlog" | sed 's/^/    /'
		echo "  --- guest ---"; tail -n 10 "$glog" | sed 's/^/    /'
		return 1
	fi
}

scene_lifecycle() {
	local log="$FSLP_LOGS/scene_exit.log"
	if ! bash "$ROOT/tests/kitboot/scene_exit.sh" hello_net "$1" >"$log" 2>&1; then
		tail -35 "$log"
		return 1
	fi
}

fslp_act "scene lifecycle" 1 scene_lifecycle || exit 1
fslp_act "two windows" 1 two_windows || exit 1
if command -v node >/dev/null 2>&1; then
	fslp_act "join by code" 1 join_by_code || exit 1
else
	echo "  (join-by-code act skipped: no node for the relay)"
fi
fslp_verdict HELLO_NET
