# Shared by the Kit recipes' act.sh files (sourced by tests/howto/run.sh).

# two_windows PORT [ENV=VALUE]... : a host and a guest of the recipe's project,
# both behind 120 ms of simulated latency. The guest starts once the host's log
# has the line $GUEST_AFTER (HOST_PLAYING unless the act sets it), so an act can
# make the guest arrive after something has already happened. HOST_ENV and
# GUEST_ENV, when the act sets them, are arrays of extra ENV=VALUE settings for
# one window. Returns when both
# drivers have finished (or 60 seconds have passed). The logs are $HOST_LOG and
# $GUEST_LOG.
two_windows() {
	local port="$1"
	shift
	: >"$HOST_LOG"
	: >"$GUEST_LOG"
	local host guest
	host=$(harness_launch host "$HOST_LOG" HELLO_ROLE=host HELLO_PORT="$port" HELLO_LATENCY=120 ${HOST_ENV[@]+"${HOST_ENV[@]}"} "$@")
	harness_ready "$HOST_LOG" "^${GUEST_AFTER:-HOST_PLAYING}" 20 "$host" || {
		echo "  port $port: the host never printed ${GUEST_AFTER:-HOST_PLAYING}"
		return 1
	}
	guest=$(harness_launch guest "$GUEST_LOG" HELLO_ROLE=join HELLO_PORT="$port" HELLO_LATENCY=120 HELLO_TOKEN=howto-guest ${GUEST_ENV[@]+"${GUEST_ENV[@]}"} "$@")
	harness_wait_all 60 "$host" "$guest"
	expect "$HOST_LOG" "^HOST_DONE" "the host did not finish"
	expect "$GUEST_LOG" "^GUEST_DONE" "the guest did not finish"
	expect_absent "$HOST_LOG" "_FAIL|SCRIPT ERROR|^ERROR" "the host reported an error"
	expect_absent "$GUEST_LOG" "_FAIL|SCRIPT ERROR|^ERROR" "the guest reported an error"
	return 0
}
