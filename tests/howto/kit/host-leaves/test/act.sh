# A guest joins and the host's process is killed. The guest returns to the
# lobby with a status line that says the host left.
act() {
	local port="$1"
	: >"$HOST_LOG"; : >"$GUEST_LOG"
	local host guest
	host=$(harness_launch host "$HOST_LOG" HELLO_ROLE=host HELLO_PORT="$port")
	harness_ready "$HOST_LOG" "^HOST_PLAYING" 20 "$host" || return 1
	guest=$(harness_launch guest "$GUEST_LOG" HELLO_PORT="$port" HELLO_TOKEN=howto-guest)
	harness_ready "$GUEST_LOG" "^GUEST_TWO_SQUARES" 20 "$guest" || {
		echo "  the guest never joined"
		return 1
	}
	kill -9 "$host" 2>/dev/null
	harness_wait_all 45 "$guest"
	expect "$GUEST_LOG" "^GUEST_BACK_IN_THE_MENU" "the guest did not return to the lobby"
	expect "$GUEST_LOG" "^GUEST_STATUS_SAYS_WHY" "the lobby did not say that the host left"
	expect "$GUEST_LOG" "^GUEST_DONE" "the guest did not finish"
	expect_absent "$GUEST_LOG" "_FAIL|SCRIPT ERROR|^ERROR" "the guest reported an error"
	return 0
}
