# Shared by the Replay recipes' act.sh files (sourced by tests/howto/run.sh).

# two_windows PORT [ENV=VALUE]... : a host and a joining player of the recipe's
# project, each behind 60 ms of simulated latency. The guest starts once the
# host's log has the line $GUEST_AFTER (HOST_READY unless the act sets it).
# Returns when both drivers have finished (or 60 seconds have passed). The logs
# are $HOST_LOG and $GUEST_LOG.
two_windows() {
	local port="$1"
	shift
	: >"$HOST_LOG"
	: >"$GUEST_LOG"
	local host guest
	host=$(harness_launch host "$HOST_LOG" REPLAY_STARTER_ROLE=host REPLAY_STARTER_PORT="$port" REPLAY_STARTER_LATENCY=60 "$@")
	harness_ready "$HOST_LOG" "^${GUEST_AFTER:-HOST_READY}" 20 "$host" || {
		echo "  port $port: the host never printed ${GUEST_AFTER:-HOST_READY}"
		return 1
	}
	guest=$(harness_launch guest "$GUEST_LOG" REPLAY_STARTER_ROLE=join REPLAY_STARTER_PORT="$port" REPLAY_STARTER_LATENCY=60 "$@")
	harness_wait_all 60 "$host" "$guest"
	expect "$HOST_LOG" "^HOST_DONE" "the host did not finish"
	expect "$GUEST_LOG" "^GUEST_DONE" "the guest did not finish"
	expect_absent "$HOST_LOG" "_FAIL|SCRIPT ERROR|^ERROR|REPLAY_STARTER_ERROR" "the host reported an error"
	expect_absent "$GUEST_LOG" "_FAIL|SCRIPT ERROR|^ERROR|REPLAY_STARTER_ERROR" "the guest reported an error"
	return 0
}
