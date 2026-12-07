# A guest joins and the host's process is killed. The guest returns to the
# lobby with the game's own line on the status line, then hosts a new game
# from that lobby.
act() {
	local port="$1"
	: >"$HOST_LOG"; : >"$GUEST_LOG"
	local host guest
	host=$(harness_launch host "$HOST_LOG" HELLO_ROLE=host HELLO_PORT="$port")
	harness_ready "$HOST_LOG" "^HOST_PLAYING" 20 "$host" || return 1
	guest=$(harness_launch guest "$GUEST_LOG" HELLO_ROLE=join HELLO_PORT="$port" HELLO_TOKEN=howto-guest)
	harness_ready "$GUEST_LOG" "^GUEST_TWO_SQUARES" 20 "$guest" || {
		echo "  the guest never joined"
		return 1
	}
	kill -9 "$host" 2>/dev/null
	harness_wait_all 60 "$guest"
	expect "$GUEST_LOG" "^GUEST_BACK_IN_THE_MENU" "the guest did not return to the lobby"
	expect "$GUEST_LOG" "^GUEST_STATUS_IN_OWN_WORDS" "the lobby did not show the game's own line"
	expect "$GUEST_LOG" "^GUEST_HOSTS_A_NEW_GAME" "the guest could not host a new game from the lobby"
	expect "$GUEST_LOG" "^GUEST_DONE" "the guest did not finish"
	expect_absent "$GUEST_LOG" "_FAIL|SCRIPT ERROR|^ERROR" "the guest reported an error"
	return 0
}
