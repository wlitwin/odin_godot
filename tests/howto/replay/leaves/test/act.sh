# A guest takes the coin and closes its window. The host sees the coin in the
# guest's bag, then back on the board, and takes it. A third window that joins
# after the guest left is refused, because the seat stays reserved, and its
# status line says why.
act() {
	local port="$1"
	local late_log="$HARNESS_LOGS/late.log" done_file="$HARNESS_LOGS/done-now"
	: >"$HOST_LOG"; : >"$GUEST_LOG"; : >"$late_log"
	rm -f "$done_file"
	local host guest late
	host=$(harness_launch host "$HOST_LOG" REPLAY_STARTER_ROLE=host REPLAY_STARTER_PORT="$port" DONE_FILE="$done_file")
	harness_ready "$HOST_LOG" "^HOST_READY" 20 "$host" || return 1
	guest=$(harness_launch guest "$GUEST_LOG" REPLAY_STARTER_ROLE=join REPLAY_STARTER_PORT="$port")
	harness_ready "$HOST_LOG" "^HOST_COIN_BACK_ON_THE_BOARD" 30 "$host" || {
		echo "  the coin never returned to the board"
		return 1
	}
	late=$(harness_launch late "$late_log" REPLAY_STARTER_ROLE=join REPLAY_STARTER_PORT="$port")
	harness_ready "$late_log" "^LATE_TOLD_THE_GAME_IS_FULL" 20 "$late"
	touch "$done_file"
	harness_wait_all 30 "$host" "$guest" "$late"
	expect "$GUEST_LOG" "^GUEST_LEAVING" "the guest never took the coin and left"
	expect "$HOST_LOG" "^HOST_GUEST_HAS_THE_COIN" "the host did not see the coin in the guest's bag"
	expect "$HOST_LOG" "^HOST_COIN_BACK_ON_THE_BOARD" "the coin did not return to the board after the guest left"
	expect "$HOST_LOG" "^HOST_TOOK_IT_MYSELF" "the host could not take the returned coin"
	expect "$HOST_LOG" "^HOST_DONE" "the host did not finish"
	expect "$late_log" "^LATE_TOLD_THE_GAME_IS_FULL" "a window that joined after the guest left was not told why it cannot play"
	expect_absent "$HOST_LOG" "_FAIL|SCRIPT ERROR|^ERROR|REPLAY_STARTER_ERROR" "the host reported an error"
	expect_absent "$late_log" "_FAIL|SCRIPT ERROR|^ERROR" "the late window reported an error"
}
