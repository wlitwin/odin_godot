#!/usr/bin/env bash
# ----------------------------------------------------------------------------
# Integration test for cavecrawl: headless processes over ENet run the real
# cave.tscn, driven by cave_test.gd, in four acts: the main story (lobby,
# chat, looting, combat, dwellers, descending a floor), save and resume,
# match flow with moderation, and host migration after kill -9.
#
# Launching, waiting for readiness, cleanup and retries come from
# build/template/test/harness.sh, the same file an installed game sources
# from addons/odin_godot/template/test/harness.sh. This file holds the
# game-specific part: the acts and their checks.
#
# Prints CAVECRAWL_OK. Run inside the Nix dev shell:
#   nix develop --command bash -c 'bash examples/cavecrawl/run.sh'
# ----------------------------------------------------------------------------
set -uo pipefail

ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
source "$ROOT/tests/platform.sh"
PROJ="${CAVE_PROJECT:-$ROOT/examples/cavecrawl}"

# A failed build must stop the run here: this script has no `set -e` (the
# acts rely on expected failures), and continuing would test the stale
# library and print a false CAVECRAWL_OK.
if ! bash "$ROOT/build/build_scripts.sh" "$PROJ"; then
	echo "CAVECRAWL_FAIL: script build failed"
	exit 1
fi
export ODIN_SCRIPTS_DLL="$PROJ/bin/libodinscripts.${ODIN_GODOT_TEST_LIB_EXT}"

HARNESS_PROJ="$PROJ"
HARNESS_DRIVER="cave_test.gd"
HARNESS_PORT_BASE=$(((RANDOM % 12000) + 50000))
source "$ROOT/build/template/test/harness.sh"

GODOT="$GODOT" ODIN_GODOT_ROOT="$ROOT" bash "$ROOT/build/import_project.sh" "$PROJ" || exit 1

# Test condition: every packet on every peer arrives 120 ms late (240 ms
# round trips). Throws must still take effect at once (prediction) while
# confirmations measurably take the slow round trip, which shows the game
# stays responsive under latency.
LATENCY_MS=120
SAVE="$HARNESS_LOGS/cave.save"
mkdir -p "$HARNESS_LOGS"

# cave_launch ROLE LOG PORT NAME TOKEN [ENV=VAL]...: the harness launcher with
# the game's environment variable names.
cave_launch() {
	local role="$1" log="$2" port="$3" name="$4" token="$5"; shift 5
	ROLE="$role" harness_launch "$role" "$log" \
		CAVE_PORT="$port" CAVE_NAME="$name" CAVE_TOKEN="$token" \
		CAVE_LATENCY="$LATENCY_MS" CAVE_SAVE="$SAVE" "$@"
}

# ---- ACT 1: the main story ---------------------------------------------------
# Its logs and save feed act 2 (resume reads the world act 1 wrote).
HLOG="$HARNESS_LOGS/host.log"
GLOG="$HARNESS_LOGS/guest.log"

story() {
	local port="$1" hlog="$HLOG" glog="$GLOG"
	: >"$hlog"; : >"$glog"
	rm -f "$SAVE"

	local hp gp
	hp=$(cave_launch host "$hlog" "$port" hosty "")
	harness_ready "$hlog" "CAVE_HOSTING" 8 "$hp" || { echo "  port $port: host never bound"; return 1; }
	gp=$(cave_launch guest "$glog" "$port" guest cave-guest-token)
	harness_wait_all 60 "$hp" "$gp"

	expect "$hlog" "CAVE_UI_READY" "host lobby UI never built"
	# kit/steamgd is in every build: with no GodotSteam installed it must
	# report "off" and leave the ENet path untouched (this check covers the
	# headless part of Steam support; the live part needs Steam).
	expect "$hlog" "CAVE_STEAM off" "steamgd absence not graceful"
	expect "$hlog" "CAVE_HOSTING" "host never hosted"
	expect "$hlog" "CAVE_PLAYERS n=2" "host never saw 2 spelunkers"
	expect "$glog" "CAVE_SEATED me=" "guest was never seated"
	# The lobby's title is the one cave.tscn stores in the Session group; the
	# code passes none.
	for log in "$hlog" "$glog"; do
		expect "$log" "CAVE_SETTINGS_TITLE_OK title=C A V E C R A W L$" "lobby title is not the scene's in $(basename "$log")"
	done
	# The REAL UI, on both peers: both names, and the local you-marker.
	expect "$hlog" "CAVE_UI \[.*hosty.*\]" "host UI missing its own name"
	expect "$hlog" "CAVE_UI \[.*guest.*\]" "host UI missing the guest"
	expect "$hlog" "CAVE_UI \[.*hosty +\(you\).*\]" "host UI missing its you-marker"
	expect "$glog" "CAVE_UI \[.*hosty.*\]" "guest UI missing the host"
	expect "$glog" "CAVE_UI \[.*guest +\(you\).*\]" "guest UI missing its you-marker"
	# Host gets a visible Start once the cave has company; the guest never does.
	expect "$hlog" "CAVE_START_VISIBLE n=1" "host Start button not shown"
	expect "$glog" "CAVE_START_VISIBLE n=0" "guest must not see a Start button"
	# Chat: each peer's line appears in both real UIs, in host order, plus
	# the host's system line about the guest joining.
	for log in "$hlog" "$glog"; do
		expect "$log" "CAVE_CHAT \[.*hosty: found a torch.*\]" "host line missing in $(basename "$log")"
		expect "$log" "CAVE_CHAT \[.*guest: on my way.*\]" "guest line missing in $(basename "$log")"
		expect "$log" "CAVE_CHAT \[.*\* guest joined the cave.*\]" "join system line missing in $(basename "$log")"
		# The guest's marker surfaces as a comms event on both peers.
		expect "$log" "CAVE_MARK player=2 kind=1" "marker missing in $(basename "$log")"
	done
	# Typed app message (@(gd_message)). On arrival the guest sends a directed
	# greeting to the host (cave_lobby_emote_send to HOST_PEER); the host
	# decodes it, sees the sender resolved to player 2 and the payload intact
	# (kind=7 spice=41), and answers with a reply addressed to the guest's seat
	# (cave_lobby_emote_send_to), which the guest prints decoded (kind=8
	# spice=42). One message type, both send procedures, both directions.
	expect "$hlog" "CAVE_WHISPER from=2 kind=7 spice=41" "host never got the guest's typed greeting (or the sender wasn't resolved)"
	expect "$glog" "CAVE_WHISPER from=[0-9]+ kind=8 spice=42" "guest never got the host's seat-addressed reply"
	# The cave. Both peers receive the world and walk to the chest themselves
	# (the prompt only shows inside the shared reach).
	for log in "$hlog" "$glog"; do
		expect "$log" "CAVE_WORLD_READY gems=3" "world missing in $(basename "$log")"
		expect "$log" "CAVE_AT_CHEST" "never reached the chest in $(basename "$log")"
		expect "$log" "CAVE_CHEST_EMPTY" "chest never emptied in $(basename "$log")"
		expect "$log" "CAVE_DOOR_OPEN" "door never opened in $(basename "$log")"
		# Conservation: exactly the 3 gems that ever existed, on every peer.
		expect "$log" "CAVE_GEMS total=3" "gems not conserved in $(basename "$log")"
	done
	# The guest sent a receipt-only request, received confirmation and saw the bag credit.
	expect "$glog" "CAVE_LOOT state=Predicted" "guest loot request was not submitted"
	expect "$glog" "CAVE_CONFIRM" "guest loot never confirmed"
	expect "$glog" "CAVE_GEMS_LOOTED mine=3" "gems never reached the guest's bag"
	# ...the host looted through the authority path, and a second grab said no.
	expect "$hlog" "CAVE_LOOT state=Applied" "host loot failed"
	expect "$hlog" "CAVE_CHEST_EMPTY torches=2" "torches never reached the host's bag"
	expect "$glog" "CAVE_LOOT_DENIED" "empty-chest grab was not denied"
	# The door toggle over the wire, and drops/pickups: the guest spills its
	# gems, the pickup materializes on BOTH peers, the host scoops it up
	# (authority path) and shows the loot in ITS real inventory UI.
	expect "$glog" "CAVE_TOGGLE applied=true" "guest door toggle failed"
	expect "$glog" "CAVE_DROP applied=true" "guest drop not predicted"
	for log in "$hlog" "$glog"; do
		expect "$log" "CAVE_PICKUP n=1 gems=3" "pickup missing in $(basename "$log")"
		expect "$log" "CAVE_GRABBED" "grab never settled in $(basename "$log")"
	done
	expect "$hlog" "CAVE_GRAB applied=true" "host grab failed"
	expect "$hlog" "CAVE_GRABBED my_gems=3" "gems never reached the host's bag"
	expect "$hlog" "CAVE_LOADOUT \[.*gem x3.*\]" "host inventory UI missing the grabbed gems"
	expect "$hlog" "CAVE_LOADOUT \[.*torch x2.*\]" "host inventory UI missing torches"
	# Combat under ${LATENCY_MS} ms of injected latency. The throw takes effect
	# at once (stamina spent in the same line) while its confirmation takes a
	# real round trip: prediction is faster than the network, and only the
	# host deals damage. One rock is one hit on both screens; three mean a
	# death, a spilled bag, a respawn and a correct scoreboard.
	expect "$glog" "CAVE_THROW predicted=true stamina=7 cd=20" "cast not predicted instantly"
	expect "$glog" "CAVE_CONFIRM dt_ms=(19[0-9]|[2-9][0-9]{2}|[0-9]{4,})" "confirm arrived impossibly fast (latency not proven)"
	# Rock visuals drawn by each peer: the shooter's own rock visibly connects
	# and the displayed hp dips to 65 while the replicated value still reads
	# 100, a round trip before the network agrees. The victim's screen plays
	# the same impact from the host's fire announcement.
	# The throw on the move: the guest's opening shot is thrown mid-stride. The
	# throw carries the origin from the shooter's own screen, so the host's
	# authoritative rock flies the shooter's line; without that, the host would
	# launch from its copy, about 30 px behind, and the shot would miss.
	expect "$glog" "CAVE_STRAFE_THROW" "the guest never threw on the move"
	expect "$glog" "CAVE_IMPACT mine=true view=65 truth=100" "shooter's impact not predicted ahead of truth"
	expect "$hlog" "CAVE_IMPACT mine=false" "victim's screen never played the impact"
	# Effects: every impact spawns a particle burst and a tween hit-flash from
	# code (fx.odin), and both peers must have played them.
	for log in "$hlog" "$glog"; do
		expect "$log" "CAVE_FX burst" "no particle burst in $(basename "$log")"
		expect "$log" "CAVE_FX flash" "no hit-flash tween in $(basename "$log")"
	done
	for log in "$hlog" "$glog"; do
		expect "$log" "CAVE_ARMED" "never armed in $(basename "$log")"
		expect "$log" "CAVE_HIT hp=65" "the rock never landed in $(basename "$log")"
		expect "$log" "CAVE_SPILLED pickups=[2-9] gems=3" "death never spilled the bag in $(basename "$log")"
		expect "$log" "CAVE_BACK" "the host never rose in $(basename "$log")"
		expect "$log" "CAVE_GEMS total=3" "gems not conserved in $(basename "$log")"
	done
	expect "$hlog" "CAVE_DIED" "the host never died"
	expect "$hlog" "CAVE_RESPAWNED" "the host never walked out of the grave"
	# The REAL scoreboard on both peers: guest 105 damage / 1 kill / 0 deaths,
	# host 0 damage / 0 kills / 1 death (plus a live ping column).
	for log in "$hlog" "$glog"; do
		expect "$log" "CAVE_SCORE \[.*guest \| [0-9]+ \| 105 \| 1 \| 0.*\]" "guest ledger row wrong in $(basename "$log")"
		expect "$log" "CAVE_SCORE \[.*hosty \| [0-9]+ \| 0 \| 0 \| 1.*\]" "host ledger row wrong in $(basename "$log")"
	done
	# The host's HUD after respawning: a full bar in the real UI tree (read at
	# the scoreboard step; the dwellers hurt the host again later).
	expect "$hlog" "CAVE_SCORE \[.*100/100.*\]" "host HUD not full after respawn"
	# Cave dwellers. The kit/ai director paces the waves; the AI runs on the
	# host only, yet the guest watches the whole hunt through replication: the
	# mood byte changes to chase, the pursuit moves on its screen
	# (owner-streamed interpolation), the bite lands, rocks clear the wave
	# (dropping torches on the floor), and the pause ends with wave 2.
	expect "$hlog" "CAVE_WAVE n=1" "wave 1 never announced"
	expect "$hlog" "CAVE_WAVE n=2" "wave 2 never announced"
	expect "$hlog" "CAVE_SLAIN left=[0-9]" "no dweller ever fell"
	for log in "$hlog" "$glog"; do
		expect "$log" "CAVE_DWELLERS n=[1-9]" "dwellers missing in $(basename "$log")"
		expect "$log" "CAVE_CHASE_SEEN" "chase never seen in $(basename "$log")"
		expect "$log" "CAVE_BITTEN" "the bite never landed in $(basename "$log")"
		expect "$log" "CAVE_WAVE_CLEARED" "wave 1 never cleared in $(basename "$log")"
		expect "$log" "CAVE_WAVE2 n=[1-9]" "wave 2 never rose in $(basename "$log")"
	done
	# The guest's view of the pursuit crossed real distance (interp motion).
	expect "$glog" "CAVE_DWELLER_MOVED d=([1-9][0-9]|[0-9]{3,})" "the pursuit never moved on the guest's screen"
	# The bandage (ability slot 1): the bitten host heals through the same
	# predicted check as the rock; the guest watches the hp climb back.
	expect "$hlog" "CAVE_HEAL applied=true" "the host never bandaged"
	for log in "$hlog" "$glog"; do
		expect "$log" "CAVE_MENDED" "the heal never showed in $(basename "$log")"
	done
	# Descending: the cleared party at the open door moves the run down a
	# floor. The old floor is despawned, the new one spawned from its def, bags
	# come along, and each owner moves to the new floor's entrance when the
	# replicated depth changes.
	for log in "$hlog" "$glog"; do
		expect "$log" "CAVE_CLEARED_FLOOR" "wave 2 never fell in $(basename "$log")"
	done
	expect "$hlog" "CAVE_DESCEND depth=2" "the host never descended the run"
	# Shared-seed generation: both processes grew the same decoration from the
	# replicated seed, so the checksums must match across processes, per
	# floor (integer-only scattering; the decoration itself is never sent).
	for d in 1 2; do
		expect_same "$hlog" "$glog" "CAVE_SCATTER depth=$d sum=[0-9]+" "floor $d procgen diverged"
	done
	# Entity blobs: the host writes a variable-length inscription per floor
	# (session_set_blob on the level); the change is sent reliably and every
	# peer prints the same text from Ev_Blob_Changed. The custom wire
	# encodings are exercised throughout this act: spelunker and relic x,y
	# travel as half floats and hp as one byte, and every movement and combat
	# check above already shows they decode.
	for d in 1 2; do
		expect_same "$hlog" "$glog" "CAVE_INSCRIPTION the walls of floor $d remember seed [0-9]+" "floor $d inscription diverged"
	done
	for log in "$hlog" "$glog"; do
		expect "$log" "CAVE_FLOOR depth=2" "owner never stepped to floor 2 in $(basename "$log")"
		expect "$log" "CAVE_DESCENDED depth=2 door=false dwellers=[0-9] chest=6" "floor 2 wrong in $(basename "$log")"
	done
	expect "$glog" "CAVE_DESCENDED depth=2 door=false dwellers=[0-9] chest=6 gems_bag=3" "the guest's bag did not cross the stairs"
	# Disconnect detection: the guest exits without a goodbye; the host must
	# see the roster shrink through the transport signal (if that signal is
	# not connected, departed players stay in the roster forever).
	expect "$hlog" "CAVE_ALONE players=1" "host never noticed the guest leave"
	expect "$hlog" "HOST_DONE" "host did not finish"
	expect "$glog" "GUEST_DONE" "guest did not finish"

	if ((!HARNESS_OK)); then
		echo "  --- host log tail ---"; tail -n 15 "$hlog" | sed 's/^/    /'
		echo "  --- guest log tail ---"; tail -n 15 "$glog" | sed 's/^/    /'
		return 1
	fi
}

# ---- ACT 2: both processes have exited. Resume the run from the save file
# in fresh ones (the host under its saved identity, the guest reclaiming hers
# by token) and keep playing it.
resume_act() {
	local port="$1"
	local h2log="$HARNESS_LOGS/resume.log" g2log="$HARNESS_LOGS/rejoin.log"
	: >"$h2log"; : >"$g2log"
	[ -f "$SAVE" ] || { echo "  FAIL: no save file was written"; return 1; }

	local h2 g2
	h2=$(cave_launch resume "$h2log" "$port" hosty "")
	harness_ready "$h2log" "CAVE_RESUMED" 12 "$h2" || true
	g2=$(cave_launch rejoin "$g2log" "$port" guest cave-guest-token)
	harness_wait_all 40 "$h2" "$g2"

	expect "$HLOG" "CAVE_SAVED ok=true" "the run was never saved"
	# The whole world back from disk, under the identity that saved it.
	expect "$h2log" "CAVE_RESUMED me=1 players=2 entities=[0-9]+ reg=[0-9]+ dwellers=3 gems=3 door=true" "the resumed world is wrong"
	# State hash: the live replicated state survived the save exactly. The
	# host's fingerprint at save time and the resumed host's fingerprint right
	# after restore (both before any further ticks) are the same number. This
	# covers the entity delta lane (dweller hp and mood; spelunker hp, bag,
	# cooldowns and effects; chest slots), which the seed checksums do not; a
	# mismatch means a field was dropped or misread in the snapshot.
	expect_same "$HLOG" "$h2log" "CAVE_STATE_HASH h=[0-9]+" "the replicated state hash did not survive save/resume (#24)"
	# The GAME BLOB restored the campaign: wave 2 in progress, and the
	# director must NOT restart wave 1 on top of the saved dwellers.
	expect "$h2log" "CAVE_BLOB wave=2" "the game blob did not restore"
	expect_absent "$h2log" "CAVE_WAVE n=1" "the director restarted the campaign"
	# The guest's persisted token reclaims her identity across process death.
	expect "$g2log" "CAVE_SEATED me=2" "rejoiner did not reclaim her id"
	expect "$g2log" "CAVE_REJOINED dwellers=3 gems=3 door=true" "the rejoined world is wrong"
	# The inscription on join: it was set before she rejoined and survived a
	# save and resume in between (the save is taken on floor 1, before the
	# descent); the resumed host must hold it, and it must reach her with the
	# world snapshot, identical, with no catch-up code in the game.
	expect_same "$h2log" "$g2log" "CAVE_INSCRIPTION the walls of floor 1 remember seed [0-9]+" "the inscription did not survive save/resume"
	# ...and the resumed run is PLAYABLE: she avenges herself on a dweller.
	expect "$g2log" "CAVE_RESUME_SLAIN dwellers=[0-2]" "the resumed run was not playable"
	# The scoreboard remembers her kill from the previous life.
	expect "$h2log" "CAVE_RESUME_SCORE \[.*guest \| [0-9]+ \| [0-9]+ \| 1 \| 0.*\]" "the ledger forgot"
	expect "$h2log" "RESUME_DONE" "resume host did not finish"
	expect "$g2log" "REJOIN_DONE" "rejoiner did not finish"

	if ((!HARNESS_OK)); then
		echo "  --- resume log tail ---"; tail -n 15 "$h2log" | sed 's/^/    /'
		echo "  --- rejoin log tail ---"; tail -n 15 "$g2log" | sed 's/^/    /'
		return 1
	fi
}

# ---- ACT 3: MATCH FLOW + MODERATION. One floor deep (CAVE_FLOORS=1):
# clearing it WINS the run on every screen; Start on the end screen runs it
# back in the SAME session; then the host kicks the guest with a ban, and the
# same token is refused when it tries to join again.
endgame() {
	local port="$1"
	local h3log="$HARNESS_LOGS/endhost.log" g3log="$HARNESS_LOGS/endguest.log" g4log="$HARNESS_LOGS/endguest2.log"
	: >"$h3log"; : >"$g3log"; : >"$g4log"

	local h3 g3 g4
	h3=$(cave_launch endhost "$h3log" "$port" hosty "" CAVE_FLOORS=1)
	harness_ready "$h3log" "CAVE_HOSTING" 8 "$h3" || { echo "  port $port: endhost never bound"; return 1; }
	g3=$(cave_launch endguest "$g3log" "$port" guest cave-end-token)
	harness_wait_all 90 "$g3"
	g4=$(cave_launch endguest2 "$g4log" "$port" guest cave-end-token)
	harness_wait_all 20 "$g4"
	harness_reap

	# OWNERSHIP TRANSFER: the relic changes hands guest -> rests -> host, and
	# the HOST'S screen watched it ride the guest (owner-streamed motion).
	for log in "$h3log" "$g3log"; do
		expect "$log" "CAVE_RELIC owner=2" "guest never carried the relic in $(basename "$log")"
		expect "$log" "CAVE_RELIC owner=0" "the relic never rested in $(basename "$log")"
		expect "$log" "CAVE_RELIC owner=1" "host never carried the relic in $(basename "$log")"
	done
	expect "$h3log" "CAVE_RELIC_MOVED d=([6-9][0-9]|[0-9]{3,})" "the carried relic never moved on the host's screen"

	# DOWNED / REVIVE: the guest downs the host on purpose and raises them
	# IN PLACE at REVIVE_HP before the bleed-out clock — CAVE_REVIVED is the
	# in-place path; a bleed-out would print CAVE_RESPAWNED and fail this.
	expect "$h3log" "CAVE_DIED" "the host never went down"
	expect "$h3log" "CAVE_REVIVED" "the host was never revived in place"
	expect "$g3log" "CAVE_REVIVE state=Predicted" "the guest never submitted the revive"
	# No exact-hp check here: the raised host is bitten and heals between
	# samples (as in the driver's mend phase). CAVE_REVIVED above already
	# checks the in-place revive below max hp; this only checks that the guest
	# saw them rise.
	expect "$g3log" "CAVE_RAISED (their_hp|my_hp)=[0-9]+" "the guest never saw the host rise"

	# THE WIN and the RESTART: one replicated byte each way, every screen.
	for log in "$h3log" "$g3log"; do
		expect "$log" "CAVE_WON depth=1" "never conquered in $(basename "$log")"
		expect "$log" "CAVE_END_UI \[.*conquered.*\]" "no end screen in $(basename "$log")"
		expect "$log" "CAVE_RESTARTED" "end screen never cleared in $(basename "$log")"
		expect "$log" "CAVE_REBORN chest=5 hp=100 players=2" "the second run is wrong in $(basename "$log")"
	done
	expect "$h3log" "CAVE_RESTART" "the host never ran it back"
	# The kick: deliberate, explained to the guest, and enforced on rejoin.
	expect "$h3log" "CAVE_KICKED player=2" "the kick never happened"
	expect "$h3log" "CAVE_KICK_ROSTER n=1" "the roster kept the kicked guest"
	expect "$g3log" "CAVE_KICKED_ME" "the guest was never told"
	expect "$g3log" "ENDGUEST_DONE" "end guest did not finish"
	expect "$g4log" "CAVE_DENIED reason=Banned" "the ban did not hold"
	expect "$g4log" "ENDGUEST2_DONE" "banned guest did not finish"

	if ((!HARNESS_OK)); then
		echo "  --- endhost log tail ---"; tail -n 15 "$h3log" | sed 's/^/    /'
		echo "  --- endguest log tail ---"; tail -n 15 "$g3log" | sed 's/^/    /'
		echo "  --- endguest2 log tail ---"; tail -n 15 "$g4log" | sed 's/^/    /'
		return 1
	fi
}

# ---- ACT 4: HOST MIGRATION. Three players; the host dies with kill -9 (no
# goodbye, no socket close); the backup holder resumes the run as the new
# host on the SAME port; the third player rejoins and reclaims their
# identity, end to end.
migration() {
	local port="$1"
	local h4log="$HARNESS_LOGS/mhost.log" g5log="$HARNESS_LOGS/mguest.log" g6log="$HARNESS_LOGS/mguest2.log"
	: >"$h4log"; : >"$g5log"; : >"$g6log"

	local h4 g5 g6
	h4=$(cave_launch mhost "$h4log" "$port" hosty "")
	harness_ready "$h4log" "CAVE_HOSTING" 8 "$h4" || { echo "  port $port: mhost never bound"; return 1; }
	g5=$(cave_launch mguest "$g5log" "$port" guest cave-m-a)
	g6=$(cave_launch mguest2 "$g6log" "$port" walker cave-m-b)
	local w5=0
	while ((w5 < 400)); do
		grep -q "CAVE_BACKUP_HELD" "$g5log" "$g6log" 2>/dev/null && break
		sleep 0.1; ((w5++))
	done
	kill -9 "$h4" 2>/dev/null # no goodbye, no FIN: a real crash is what this act tests
	harness_wait_all 90 "$g5" "$g6"

	# The two guests' joins race under the simulated latency, so either
	# process may be player 2, and the checks look across both logs: exactly
	# one successor (named in advance, receives the succession, takes over,
	# is rejoined) and exactly one other guest (reconnects, reclaims its
	# seat, sees the world).
	grep -q "CAVE_BACKUP size=" "$g5log" "$g6log" || { echo "  FAIL: the backup never shipped"; HARNESS_OK=0; }
	expect "$h4log" "CAVE_SUCCESSOR_NAMED player=2 addr=" "the successor was never named"
	local mine; mine=$(cat "$g5log" "$g6log" | grep -c "CAVE_TAKING_OVER")
	((mine == 1)) || { echo "  FAIL: successors that took over: $mine (want exactly 1)"; HARNESS_OK=0; }
	grep -qE "CAVE_TAKEOVER me=[0-9]+ players=3 entities=[0-9]+ dwellers=[0-9]+" "$g5log" "$g6log" || { echo "  FAIL: the takeover failed"; HARNESS_OK=0; }
	grep -q "CAVE_REJOINED players=2" "$g5log" "$g6log" || { echo "  FAIL: nobody rejoined the new host"; HARNESS_OK=0; }
	grep -qE "CAVE_RECONNECTING try=[0-9]+" "$g5log" "$g6log" || { echo "  FAIL: nobody reconnected to the successor"; HARNESS_OK=0; }
	grep -q "CAVE_REJOINING" "$g5log" "$g6log" || { echo "  FAIL: the reconnecting guest never rejoined"; HARNESS_OK=0; }
	grep -qE "CAVE_RETURNED players=[2-3] dwellers=[0-9]+" "$g5log" "$g6log" || { echo "  FAIL: the reconnecting guest's world is wrong"; HARNESS_OK=0; }
	expect "$g5log" "MGUEST_DONE" "mguest did not finish"
	expect "$g6log" "MGUEST2_DONE" "mguest2 did not finish"

	if ((!HARNESS_OK)); then
		echo "  --- mhost log tail ---"; tail -n 12 "$h4log" | sed 's/^/    /'
		echo "  --- mguest log tail ---"; tail -n 12 "$g5log" | sed 's/^/    /'
		echo "  --- mguest2 log tail ---"; tail -n 12 "$g6log" | sed 's/^/    /'
		return 1
	fi
}

harness_act "the story" 5 story && harness_act "resume + rejoin" 3 resume_act
harness_act "match flow + moderation" 3 endgame
harness_act "host migration" 3 migration

if harness_verdict CAVECRAWL; then
	echo "  --- host ---"; grep -E "CAVE_" "$HLOG" | sed 's/^/    /'
	echo "  --- guest ---"; grep -E "CAVE_" "$GLOG" | sed 's/^/    /'
	exit 0
fi
exit 1
