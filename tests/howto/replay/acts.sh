# Shared by the Replay recipes' act.sh files (sourced by tests/howto/run.sh).

# two_windows PORT [ENV=VALUE]... : a host and a joining player of the recipe's
# project, each behind 60 ms of simulated latency. The guest starts once the
# host's log has the line $GUEST_AFTER (HOST_READY unless the act sets it).
# Returns when both drivers have finished (or 60 seconds have passed). The logs
# are $HOST_LOG and $GUEST_LOG. The launch settings carry the starter's prefix,
# REPLAY_STARTER; an act for another game sets SETTINGS to that game's prefix.
two_windows() {
	local port="$1" prefix="${SETTINGS:-REPLAY_STARTER}"
	shift
	: >"$HOST_LOG"
	: >"$GUEST_LOG"
	local host guest
	host=$(harness_launch host "$HOST_LOG" "${prefix}_ROLE=host" "${prefix}_PORT=$port" "${prefix}_LATENCY=60" "$@")
	harness_ready "$HOST_LOG" "^${GUEST_AFTER:-HOST_READY}" 20 "$host" || {
		echo "  port $port: the host never printed ${GUEST_AFTER:-HOST_READY}"
		return 1
	}
	guest=$(harness_launch guest "$GUEST_LOG" "${prefix}_ROLE=join" "${prefix}_PORT=$port" "${prefix}_LATENCY=60" "$@")
	harness_wait_all 60 "$host" "$guest"
	expect "$HOST_LOG" "^HOST_DONE" "the host did not finish"
	expect "$GUEST_LOG" "^GUEST_DONE" "the guest did not finish"
	expect_absent "$HOST_LOG" "_FAIL|SCRIPT ERROR|^ERROR|${prefix}_ERROR" "the host reported an error"
	expect_absent "$GUEST_LOG" "_FAIL|SCRIPT ERROR|^ERROR|${prefix}_ERROR" "the guest reported an error"
	return 0
}
