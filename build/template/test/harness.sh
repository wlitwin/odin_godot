#!/usr/bin/env bash
# ----------------------------------------------------------------------------
# The multiplayer integration-test harness. Source this from your game's run.sh.
#
# The pattern: launch N headless processes under injected latency, drive them
# with a GDScript SceneTree script (see driver.gd in this directory) that
# presses the same code paths the UI fires and PRINTS what it sees, then assert
# over the LOGS. Verdicts come from log greps, never process exit codes: the
# launch subshell owns the pids, so you cannot `wait` for them.
#
#   source addons/odin_godot/template/test/harness.sh   # (in this repo:
#                                                       #  build/template/test/harness.sh)
#   harness_build                             # scripts through the addon + --import
#
#   duel() {                                  # one ACT: a self-contained scenario
#       local port="$1" hlog="$HARNESS_LOGS/h.log" glog="$HARNESS_LOGS/g.log"
#       local hp gp
#       hp=$(harness_launch host  "$hlog" MYGAME_PORT="$port" ROLE=host)
#       harness_ready "$hlog" "HOSTING" 15 "$hp" || return 1   # wait for the bind, or retry
#       gp=$(harness_launch guest "$glog" MYGAME_PORT="$port" ROLE=guest MYGAME_LATENCY=120)
#       harness_wait_all 90 "$hp" "$gp"
#       expect      "$hlog" "GAME_STARTED"                  "the round never started"
#       expect_same "$hlog" "$glog" "WORLD_SEED sum=[0-9]*" "the worlds diverged"
#   }
#   harness_act "duel" 3 duel                 # 3 tries, fresh port each
#   harness_verdict MYGAME                    # prints MYGAME_OK / MYGAME_FAIL
#
# Conventions worth copying from the examples (cavecrawl, quickdraw):
#   * a queries.odin of @(gd_method)s is how the driver reads the game, and
#     scriptgen GENERATES the basic reads: per replicated scalar
#     field of every `entity=` kind, `probe_<kind>_<field>(id)` (0 = mine),
#     plus `probe_<kind>_count()` and `probe_my_<kind>()`. Hand-write only
#     the reads specific to your game (a derived view, a nearest-scan).
#   * drivers print ROLE_DONE on success and ROLE_FAIL on any timeout
#   * one grep-able UPPERCASE tag per fact; assert the fact on EVERY peer
#     that should observe it (and byte-identical where determinism matters)
#   * inject a bad network link through the launch settings your Options.env
#     prefix enables (<ENV>_LATENCY / _JITTER / _LOSS). Many problems you can
#     feel in play only appear above 100ms, and localhost hides them.
# ----------------------------------------------------------------------------

: "${GODOT:=/Applications/Godot.app/Contents/MacOS/Godot}"
: "${HARNESS_PROJ:=$(pwd)}"
: "${HARNESS_DRIVER:=driver.gd}"
: "${HARNESS_LOGS:=$HARNESS_PROJ/.runlogs}"

HARNESS_OK=1        # the current act's verdict accumulator (expect* clear it)
HARNESS_RUN_OK=1    # the whole run's verdict (an act that uses up its tries clears it)
mkdir -p "$HARNESS_LOGS"
# The list of launched pids is a FILE, not a shell array, because launchers
# run inside command substitution (`hp=$(harness_launch ...)`), which is a
# subshell: an array append there changes a COPY, and the parent would reap
# nothing and leave headless processes running. A custom launcher adds its
# pid to the list with:  echo $! >> "$HARNESS_PIDS"
HARNESS_PIDS="$HARNESS_LOGS/.pids"
: >"$HARNESS_PIDS"

# Build the scripts through the ADDON (the same path a user of the installed
# addon takes) and run the one-time --import pass headless runs need to
# discover the extension.
harness_build() {
	ODIN_GODOT_ROOT="$HARNESS_PROJ/addons/odin_godot" SKIP_CORE=1 \
		bash "$HARNESS_PROJ/addons/odin_godot/build/build_scripts.sh" "$HARNESS_PROJ" || return 1
	"$GODOT" --headless --path "$HARNESS_PROJ" --import >/dev/null 2>&1 || true
}

# harness_launch NAME LOG [ENV=VAL]... — one headless peer; echoes its pid (and
# adds it to the pid list for harness_reap).
harness_launch() {
	local name="$1" log="$2"; shift 2
	mkdir -p "$(dirname "$log")"
	env "$@" ROLE="${ROLE:-$name}" \
		"$GODOT" --headless --path "$HARNESS_PROJ" --script "$HARNESS_DRIVER" \
		>"$log" 2>&1 &
	echo $! >>"$HARNESS_PIDS"
	echo $!
}

# harness_ready LOG PATTERN SECS PID — wait for the log line that confirms a step
# (a bind, a join) before launching the next peer. Fails fast if the process
# died first, for example because its port was already in use; pair it with
# harness_act's retry.
harness_ready() {
	local log="$1" pat="$2" secs="$3" pid="$4"
	local deadline=$((SECONDS + secs))
	while ((SECONDS < deadline)); do
		grep -qE "$pat" "$log" 2>/dev/null && return 0
		if [ -n "$pid" ] && ! kill -0 "$pid" 2>/dev/null; then return 1; fi
		sleep 0.2
	done
	return 1
}

# Wait (up to SECS) for every pid to exit — the normal path: drivers quit
# themselves after ROLE_DONE/ROLE_FAIL. Stragglers past the deadline are
# reaped GRACEFULLY (the act has failed by then; the logs still matter).
harness_wait_all() {
	local secs="$1"; shift
	local deadline=$((SECONDS + secs))
	local live=1
	while ((live)); do
		live=0
		for p in "$@"; do
			kill -0 "$p" 2>/dev/null && live=1
		done
		((live)) || break
		((SECONDS >= deadline)) && { harness_reap "$@"; break; }
		sleep 0.2
	done
}

# harness_reap [PID]... — end processes without losing their last output: TERM,
# a short grace for stdout to flush, then -9 for anything still running.
# A raw kill -9 truncates the log buffer, and a truncated log can hide why a
# process hung. No args = everything this act launched. Call kill -9 yourself
# when the crash IS the test (host-migration acts kill the host on purpose).
harness_reap() {
	local pids=("$@")
	if ((${#pids[@]} == 0)) && [ -s "$HARNESS_PIDS" ]; then
		while read -r p; do pids+=("$p"); done <"$HARNESS_PIDS"
	fi
	((${#pids[@]})) || return 0
	kill "${pids[@]}" 2>/dev/null
	local deadline=$((SECONDS + 8)) live=1
	while ((live && SECONDS < deadline)); do
		live=0
		for p in "${pids[@]}"; do kill -0 "$p" 2>/dev/null && live=1; done
		((live)) && sleep 0.2
	done
	((live)) && kill -9 "${pids[@]}" 2>/dev/null
	: >"$HARNESS_PIDS"
	return 0
}

# harness_act NAME TRIES FN — run one scenario with per-act retries on fresh
# ports. FN receives a port; it returns nonzero (or lets an expect* fail) to
# spend a try. A bind conflict at first boot on a shared CI machine should
# cost a retry, not the run. An act that uses up its tries marks the RUN
# failed; later acts still execute, so one run reports every failure.
: "${HARNESS_PORT_BASE:=$((20000 + RANDOM % 20000))}"
HARNESS_ACT_NO=0
harness_act() {
	local name="$1" tries="$2" fn="$3"
	HARNESS_ACT_NO=$((HARNESS_ACT_NO + 1))
	local try port
	for ((try = 1; try <= tries; try++)); do
		port=$((HARNESS_PORT_BASE + HARNESS_ACT_NO * 16 + try))
		echo "==> act $name (try $try, port $port)"
		HARNESS_OK=1
		: >"$HARNESS_PIDS"
		if "$fn" "$port" && ((HARNESS_OK)); then
			echo "  PASS: $name"
			return 0
		fi
		harness_reap
		((try < tries)) && echo "  retry: $name"
	done
	echo "  SPENT: $name failed $tries tries"
	HARNESS_RUN_OK=0
	return 1
}

# expect LOG PATTERN MSG — the fact must appear in the log.
expect() {
	grep -qE "$2" "$1" || { echo "  FAIL: $3"; HARNESS_OK=0; }
}

# expect_same LOG1 LOG2 PATTERN MSG — capture the first match from LOG1 and
# demand it BYTE-IDENTICAL in LOG2 (checksums, seeds, other values that must
# match exactly).
expect_same() {
	local got; got=$(grep -m1 -oE "$3" "$1")
	if [ -z "$got" ]; then
		echo "  FAIL: $4 (never appeared in $(basename "$1"))"; HARNESS_OK=0; return
	fi
	grep -qF "$got" "$2" || { echo "  FAIL: $4 ($got)"; HARNESS_OK=0; }
}

# expect_absent LOG PATTERN MSG — driver *_FAIL lines, error spew. Like the
# other expect* checks it records a failure in HARNESS_OK and returns 0 either
# way, so it can be the last line of an act.
expect_absent() {
	if grep -qE "$2" "$1"; then
		echo "  FAIL: $3 ($(grep -m1 -E "$2" "$1"))"
		HARNESS_OK=0
	fi
}

# expect_count LOG PATTERN MIN MSG — the fact must appear at least MIN times
# (waves survived, pickups looted, scoreboard rows).
expect_count() {
	local n; n=$(grep -cE "$2" "$1")
	((n >= $3)) || { echo "  FAIL: $4 (saw $n, wanted >= $3)"; HARNESS_OK=0; }
}

# harness_verdict PREFIX — prints PREFIX_OK/PREFIX_FAIL from the RUN verdict
# (an act left un-acted still counts: a bare-expect script works too),
# returns accordingly, and resets both accumulators for reuse.
harness_verdict() {
	if ((HARNESS_RUN_OK && HARNESS_OK)); then
		echo "$1_OK"
		return 0
	fi
	echo "$1_FAIL"
	HARNESS_OK=1
	HARNESS_RUN_OK=1
	return 1
}
