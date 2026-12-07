#!/usr/bin/env bash
# ----------------------------------------------------------------------------
# HELLO_NET: the quickstart example's test — two headless windows under 120ms
# injected latency; both squares start at the scene's spawn points, the host
# walks, the guest watches the walk arrive over the network, and every square's
# node stands at its replicated position on every frame. Roles come from the
# HELLO_ROLE launch setting, and the driver (hello_test.gd) reads the game
# through generated test probes. Every window also checks the Inspector's
# Session group, the game node's signal list and the lobby title it saves,
# the method list the editor's Connect dialog offers, and that the session
# signals it heard and the roster() it read agree with the probes. One act runs a
# host whose role, port, title and minimum player count come only from the
# scene, and one a guest that joins with a button the scene connects to the
# game node's on_join. Two more run the same game with its network stack on
# a child node, and in a scene autoload that survives a scene change
# (tests/kitboot/session_placement.sh). Prints HELLO_NET_OK.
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

HARNESS_PROJ="$PROJ"
HARNESS_DRIVER="hello_test.gd"
source "$ROOT/build/template/test/harness.sh"

# Use ordinary editor startup. Fast --import shutdown currently races Godot's
# deferred extension documentation; never hide an importer failure here.
if ! "$GODOT" --headless --path "$PROJ" --editor --quit-after 120 >"$HARNESS_LOGS/editor.log" 2>&1; then
	cat "$HARNESS_LOGS/editor.log"
	exit 1
fi
if grep -Eq 'SCRIPT ERROR|ERROR:|leaked at exit|resources still in use' "$HARNESS_LOGS/editor.log"; then
	cat "$HARNESS_LOGS/editor.log"
	exit 1
fi

# The methods the editor's Connect dialog offers for the game node: the lobby
# methods and roster(), not the transport forwards or the test probes.
if ! SCENE=res://hello.tscn "$GODOT" --headless --editor --path "$PROJ" --script "$ROOT/tests/kitboot/editor_methods.gd" \
	>"$HARNESS_LOGS/editor_methods.log" 2>&1 || ! grep -q '^EDITOR_METHODS_OK' "$HARNESS_LOGS/editor_methods.log"; then
	cat "$HARNESS_LOGS/editor_methods.log"
	echo "HELLO_NET_FAIL: the Connect dialog's method list is wrong"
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
	expect "$hlog" "HELLO_SETTINGS_INSPECTOR_OK" "the host's Session group is not listed as the Inspector shows it"
	expect "$glog" "HELLO_SETTINGS_INSPECTOR_OK" "the guest's Session group is not listed as the Inspector shows it"
	expect "$hlog" "HELLO_SETTINGS_TITLE_OK" "the host's lobby does not show the scene's title"
	expect "$glog" "HELLO_SETTINGS_TITLE_OK" "the guest's lobby does not show the scene's title"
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
	expect "$hlog" "HELLO_SIGNALS_OK seated=1 " "the host's session signals disagree with its probes"
	expect "$glog" "HELLO_SIGNALS_OK seated=2 " "the guest's session signals disagree with its probes"
	expect "$hlog" "HELLO_METHODS_LISTED_OK" "the host's method list offers internal methods or misses the lobby's"
	expect "$glog" "HELLO_METHODS_LISTED_OK" "the guest's method list offers internal methods or misses the lobby's"
	expect "$hlog" "HELLO_ROSTER_OK" "the host's roster() disagrees with its probes"
	expect "$glog" "HELLO_ROSTER_OK" "the guest's roster() disagrees with its probes"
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

# JOIN BY CODE: the same two windows, but the guest joins with the host's
# four-letter code instead of an address. The signaling server (the one the
# browser build uses, in native room mode) answers with the host's endpoint
# and the join proceeds as plain ENet. Both windows get the signaling server
# through the HELLO_SIGNALING launch setting and the guest gets the code
# through HELLO_CODE, the same value a player would type into the lobby's code
# field. Needs node for the signaling server; skipped without it.
join_by_code() {
	local port="$1"
	local sigport=$((port + 7))
	node "$ROOT/tests/webrtc/signal_server.mjs" "$sigport" >"$HARNESS_LOGS/signal.log" 2>&1 &
	local sigpid=$!
	harness_ready "$HARNESS_LOGS/signal.log" "signal: listening" 10 "$sigpid" || { kill "$sigpid" 2>/dev/null; echo "  the signaling server never listened"; return 1; }
	local signaling="ws://127.0.0.1:$sigport/rtc"
	local hlog="$HARNESS_LOGS/chost.log" glog="$HARNESS_LOGS/cguest.log"
	: >"$hlog"; : >"$glog"
	local hp gp code
	hp=$(harness_launch host "$hlog" HELLO_ROLE=host HELLO_PORT="$port" HELLO_SIGNALING="$signaling" HELLO_LATENCY=120)
	if ! harness_ready "$hlog" "HELLO_CODE room=" 15 "$hp"; then
		kill "$sigpid" 2>/dev/null
		echo "  the code never minted"; return 1
	fi
	code=$(grep -m1 -oE "HELLO_CODE room=[A-Z0-9]+" "$hlog" | cut -d= -f2)
	# The guest's address setting is a reserved, unroutable one (TEST-NET-1)
	# and it has no port setting, so seating at all proves the signaling server resolved
	# the code to the host's real endpoint.
	gp=$(harness_launch guest "$glog" HELLO_ROLE=join HELLO_CODE="$code" HELLO_SIGNALING="$signaling" HELLO_ADDRESS=192.0.2.1 HELLO_LATENCY=120 HELLO_TOKEN=hello-code-guest)
	harness_wait_all 45 "$hp" "$gp"
	kill "$sigpid" 2>/dev/null

	expect "$glog" "HELLO_SEATED me=2" "the code-joiner was never seated"
	expect "$glog" "HELLO_BORN_PRESENTATION_OK" "code-joiner birth presentation was incomplete"
	expect "$glog" "HELLO_SPAWN_POINTS_OK" "the code-joiner's squares did not start at the spawn points"
	expect "$glog" "HELLO_NODES_FOLLOW_OK frames=[1-9]" "the code-joiner's square nodes did not follow their positions"
	expect "$glog" "HELLO_SAW_WALK d=([6-9][0-9]|[0-9]{3,})" "the walk never crossed the code-brokered wire"
	expect "$glog" "HELLO_SIGNALS_OK seated=2 " "the code-joiner's session signals disagree with its probes"
	expect "$hlog" "HOST_DONE" "coded host did not finish"
	expect "$glog" "GUEST_DONE" "code-joiner did not finish"
	if grep -Eq 'SCRIPT ERROR|ERROR:|leaked at exit|resources still in use' "$hlog" "$glog"; then
		echo "  FAIL: runtime errors or retained resources"
		HARNESS_OK=0
	fi

	if ((!HARNESS_OK)); then
		echo "  --- signal ---"; tail -n 6 "$HARNESS_LOGS/signal.log" | sed 's/^/    /'
		echo "  --- host ---"; tail -n 10 "$hlog" | sed 's/^/    /'
		echo "  --- guest ---"; tail -n 10 "$glog" | sed 's/^/    /'
		return 1
	fi
}

# SCENE SETTINGS: the Session group saved in the scene drives the game with no
# code change. The host loads a copy of hello.tscn whose Role is Host, whose
# Port is this act's port, whose Min Players is 2 and whose title differs, and
# gets no launch settings: it hosts on the scene's port, shows the scene's
# title, and waits alone until the guest is seated, when Start appears and the
# driver presses it. The guest loads a copy whose Role is also Host and whose
# Port is wrong, and joins through `--role=join --port=<port>` on its command
# line, so seating at all proves both launch settings win over the scene.
settings_scene() {
	local out="$1" port="$2"
	python3 - "$PROJ/hello.tscn" "$out" "$port" <<'PY'
import sys
from pathlib import Path
src, out, port = sys.argv[1:]
text = Path(src).read_text()
for old, new in [
    ('session_title = "HELLO, MULTIPLAYER"', 'session_title = "SCENE SETTINGS"'),
    ('session_min_players = 1', f'session_role = 2\nsession_min_players = 2\nsession_port = {port}'),
]:
    assert text.count(old) == 1, old
    text = text.replace(old, new)
Path(out).write_text(text)
PY
}

# harness_launch with game arguments: NAME LOG [ENV=VAL]... -- [ARGUMENT]...
launch_with_args() {
	local name="$1" log="$2"; shift 2
	local vars=()
	while (($#)) && [[ "$1" != "--" ]]; do vars+=("$1"); shift; done
	shift
	env "${vars[@]}" ROLE="$name" "$GODOT" --headless --path "$HARNESS_PROJ" --script "$HARNESS_DRIVER" -- "$@" >"$log" 2>&1 &
	echo $! >>"$HARNESS_PIDS"
	echo $!
}

scene_settings() {
	local port="$1"
	local hlog="$HARNESS_LOGS/shost.log" glog="$HARNESS_LOGS/sguest.log"
	: >"$hlog"; : >"$glog"
	# Inside the project, so the game loads them as res:// scenes.
	mkdir -p "$PROJ/.runlogs"
	settings_scene "$PROJ/.runlogs/settings_host.tscn" "$port" || return 1
	settings_scene "$PROJ/.runlogs/settings_guest.tscn" "$((port + 3))" || return 1
	local settings=(EXPECT_TITLE="SCENE SETTINGS" EXPECT_MIN_PLAYERS=2 HELLO_LATENCY=120)
	local hp gp
	hp=$(harness_launch host "$hlog" SCENE=res://.runlogs/settings_host.tscn PRESS_START=1 "${settings[@]}")
	harness_ready "$hlog" "HELLO_START_WAITING" 10 "$hp" || { echo "  port $port: the scene's host never waited for players"; return 1; }
	gp=$(launch_with_args guest "$glog" SCENE=res://.runlogs/settings_guest.tscn HELLO_TOKEN=hello-settings-guest "${settings[@]}" \
		-- --role=join --port="$port")
	harness_wait_all 45 "$hp" "$gp"

	expect "$hlog" "HELLO_SETTINGS_INSPECTOR_OK" "the host's scene values were not loaded"
	expect "$glog" "HELLO_SETTINGS_INSPECTOR_OK" "the guest's scene values were not loaded"
	expect "$hlog" "HELLO_SETTINGS_TITLE_OK" "the host's lobby does not show the scene's title"
	expect "$glog" "HELLO_SETTINGS_TITLE_OK" "the guest's lobby does not show the scene's title"
	expect "$hlog" "HELLO_SEATED me=1" "the scene's Role did not host"
	expect "$hlog" "HELLO_START_WAITING" "the host did not wait for Min Players"
	expect "$glog" "HELLO_SEATED me=2" "--role=join and --port did not win over the guest scene's Role and Port"
	expect "$hlog" "HELLO_START_PRESSED" "Start never appeared once Min Players were seated"
	expect "$hlog" "HELLO_TWO_UP me=1" "the host never saw both squares"
	expect "$glog" "HELLO_TWO_UP" "the guest never saw both squares"
	expect "$glog" "HELLO_SAW_WALK d=([6-9][0-9]|[0-9]{3,})" "the walk never crossed the wire"
	expect "$hlog" "HELLO_SIGNALS_OK seated=1 " "the scene host's session signals disagree with its probes"
	expect "$glog" "HELLO_SIGNALS_OK seated=2 " "the scene guest's session signals disagree with its probes"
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

# SCENE WIRING: the game node's method and session signal, connected in a
# scene file with no code. The guest loads a copy of hello.tscn with one more
# node, a Button, and two connections: the button's `pressed` to the game
# node's `on_join`, and the game node's `started` to the button's `hide`. The
# guest has no role, so it waits in the lobby until the driver presses that
# button; seating at all proves the button joined, and the driver checks the
# button is hidden once play begins. The host is an ordinary one.
wired_scene() {
	python3 - "$PROJ/hello.tscn" "$1" <<'PY'
import sys
from pathlib import Path
src, out = sys.argv[1:]
text = Path(src).read_text()
assert text.count('[node name="HelloNet" type="Node2D"]') == 1, "hello.tscn's root is not the HelloNet node"
text += '''
[node name="JoinButton" type="Button" parent="."]
offset_left = 8.0
offset_top = 8.0
text = "Join"

[connection signal="pressed" from="JoinButton" to="." method="on_join"]
[connection signal="started" from="." to="JoinButton" method="hide"]
'''
Path(out).write_text(text)
PY
}

scene_wiring() {
	local port="$1"
	local hlog="$HARNESS_LOGS/whost.log" glog="$HARNESS_LOGS/wguest.log"
	: >"$hlog"; : >"$glog"
	mkdir -p "$PROJ/.runlogs"
	wired_scene "$PROJ/.runlogs/wired_guest.tscn" || return 1
	local hp gp
	hp=$(harness_launch host "$hlog" HELLO_ROLE=host HELLO_PORT="$port" HELLO_LATENCY=120)
	harness_ready "$hlog" "HELLO_STARTED" 10 "$hp" || { echo "  port $port: host never started"; return 1; }
	gp=$(harness_launch guest "$glog" SCENE=res://.runlogs/wired_guest.tscn PRESS_JOIN=1 HELLO_PORT="$port" \
		HELLO_LATENCY=120 HELLO_TOKEN=hello-wired-guest)
	harness_wait_all 45 "$hp" "$gp"

	expect "$glog" "HELLO_SCENE_JOIN_PRESSED" "the guest never pressed the scene's button"
	expect "$glog" "HELLO_SEATED me=2" "the scene's button, connected to on_join, did not join"
	expect "$glog" "HELLO_SCENE_WIRING_OK" "the scene's started connection did not hide its button"
	expect "$glog" "HELLO_TWO_UP" "the wired guest never saw both squares"
	expect "$glog" "HELLO_SAW_WALK d=([6-9][0-9]|[0-9]{3,})" "the walk never reached the wired guest"
	expect "$hlog" "HELLO_SIGNALS_OK seated=1 " "the host's session signals disagree with its probes"
	expect "$glog" "HELLO_SIGNALS_OK seated=2 " "the wired guest's session signals disagree with its probes"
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

scene_lifecycle() {
	local log="$HARNESS_LOGS/scene_exit.log"
	if ! bash "$ROOT/tests/kitboot/scene_exit.sh" hello_net "$1" >"$log" 2>&1; then
		tail -35 "$log"
		return 1
	fi
}

# SESSION PLACEMENTS: the recipes in docs/kit/boot.md's "Where the session can
# live", run on copies of this game: the network stack on a child node, and
# the same child as a scene autoload that survives a scene change (see
# tests/kitboot/session_placement.sh).
session_placement() {
	local mode="$1" port="$2"
	local log="$HARNESS_LOGS/session_$mode.log"
	if ! bash "$ROOT/tests/kitboot/session_placement.sh" "$mode" "$port" >"$log" 2>&1 \
		|| ! grep -q "^KIT_SESSION_PLACEMENT_OK mode=$mode\$" "$log"; then
		tail -35 "$log"
		return 1
	fi
}
# HOST LOST: the host's process is killed while a guest plays. This game has no
# migration hooks and no host_left hook, so Kit itself has to end the guest's
# run: back to the lobby with the world cleared and the reason on the status
# line. The guest was started with HELLO_ROLE=join and must not try to join
# again. It then hosts from that lobby on the same port, in the same process,
# and a third window joins the new game.
host_lost() {
	local port="$1"
	local hlog="$HARNESS_LOGS/lost_host.log" glog="$HARNESS_LOGS/lost_guest.log" llog="$HARNESS_LOGS/lost_late.log"
	: >"$hlog"; : >"$glog"; : >"$llog"
	local hp gp lp killed
	hp=$(HARNESS_DRIVER=host_lost_test.gd harness_launch host "$hlog" HELLO_ROLE=host HELLO_PORT="$port")
	harness_ready "$hlog" "^HOST_PLAYING" 10 "$hp" || { echo "  port $port: host never started"; return 1; }
	gp=$(HARNESS_DRIVER=host_lost_test.gd harness_launch guest "$glog" HELLO_ROLE=join HELLO_PORT="$port" HELLO_TOKEN=lost-guest)
	harness_ready "$glog" "^GUEST_TWO_SQUARES" 15 "$gp" || { echo "  the guest never joined"; tail -n 10 "$glog" | sed 's/^/    /'; return 1; }
	kill -9 "$hp" 2>/dev/null
	killed=$SECONDS
	if harness_ready "$glog" "^GUEST_BACK_IN_THE_MENU" 30 "$gp"; then
		echo "  the guest was back in the lobby $((SECONDS - killed))s after the host was killed"
	fi
	if harness_ready "$glog" "^GUEST_REHOSTED" 15 "$gp"; then
		lp=$(HARNESS_DRIVER=host_lost_test.gd harness_launch late "$llog" HELLO_ROLE=join HELLO_PORT="$port" HELLO_TOKEN=lost-late)
		harness_wait_all 30 "$gp" "$lp"
	else
		harness_wait_all 5 "$gp"
	fi

	expect "$glog" "^GUEST_BACK_IN_THE_MENU" "the guest did not return to a complete lobby after the host was lost"
	expect "$glog" "^GUEST_REHOSTED" "the guest could not host a new game from that lobby"
	expect "$llog" "^LATE_JOINED" "a third window could not join the guest's new game"
	expect "$glog" "^GUEST_LATE_ARRIVED" "the guest's new game never showed the third window's square"
	expect_absent "$glog" "_FAIL|SCRIPT ERROR|^ERROR" "the guest reported an error"
	expect_absent "$llog" "_FAIL|SCRIPT ERROR|^ERROR" "the third window reported an error"

	if ((!HARNESS_OK)); then
		echo "  --- guest ---"; tail -n 12 "$glog" | sed 's/^/    /'
		echo "  --- late ---"; tail -n 8 "$llog" | sed 's/^/    /'
		return 1
	fi
}

session_child() { session_placement child "$1"; }
session_autoload() { session_placement autoload "$1"; }

harness_act "scene lifecycle" 1 scene_lifecycle || exit 1
harness_act "two windows" 1 two_windows || exit 1
harness_act "scene settings" 1 scene_settings || exit 1
harness_act "scene wiring" 1 scene_wiring || exit 1
harness_act "host lost" 1 host_lost || exit 1
harness_act "session on a child node" 1 session_child || exit 1
harness_act "session autoload" 1 session_autoload || exit 1
if command -v node >/dev/null 2>&1; then
	harness_act "join by code" 1 join_by_code || exit 1
else
	echo "  (join-by-code act skipped: no node for the signaling server)"
fi
harness_verdict HELLO_NET
