# A guest takes the coin and closes its window. The host sees the coin in the
# guest's bag, then back on the board, and takes it.
act() {
	local port="$1"
	: >"$HOST_LOG"; : >"$GUEST_LOG"
	local host guest
	host=$(harness_launch host "$HOST_LOG" REPLAY_STARTER_ROLE=host REPLAY_STARTER_PORT="$port")
	harness_ready "$HOST_LOG" "^HOST_READY" 20 "$host" || return 1
	guest=$(harness_launch guest "$GUEST_LOG" REPLAY_STARTER_ROLE=join REPLAY_STARTER_PORT="$port")
	harness_wait_all 60 "$host" "$guest"
	expect "$GUEST_LOG" "^GUEST_LEAVING" "the guest never took the coin and left"
	expect "$HOST_LOG" "^HOST_GUEST_HAS_THE_COIN" "the host did not see the coin in the guest's bag"
	expect "$HOST_LOG" "^HOST_COIN_BACK_ON_THE_BOARD" "the coin did not return to the board after the guest left"
	expect "$HOST_LOG" "^HOST_TOOK_IT_MYSELF" "the host could not take the returned coin"
	expect "$HOST_LOG" "^HOST_DONE" "the host did not finish"
	expect_absent "$HOST_LOG" "_FAIL|SCRIPT ERROR|^ERROR|REPLAY_STARTER_ERROR" "the host reported an error"
}
