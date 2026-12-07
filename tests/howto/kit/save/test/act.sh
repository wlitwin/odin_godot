# First run: the host and a guest walk to their places and the host saves.
# Second run, in new processes: the host loads the file from its lobby and
# both squares stand where they stood; the guest joins with the token it had,
# finds its square where it left it, and moves it.
act() {
	local port="$1"
	HOST_ENV=(HELLO_TOKEN=howto-host PART=first)
	GUEST_ENV=(PART=first)
	two_windows "$port" || return 1
	expect "$HOST_LOG" "^HOST_SAVED" "the host did not save the game"
	((HARNESS_OK)) || return 1

	: >"$HOST_LOG"; : >"$GUEST_LOG"
	local host guest
	# No role: this window starts in the lobby and loads from there.
	host=$(harness_launch host "$HOST_LOG" HELLO_PORT="$port" HELLO_TOKEN=howto-host HELLO_LATENCY=120 PART=second)
	harness_ready "$HOST_LOG" "^HOST_LOADED_BOTH_IN_PLACE" 20 "$host" || {
		echo "  the loaded game did not show both squares where they stood"
		return 1
	}
	guest=$(harness_launch guest "$GUEST_LOG" HELLO_ROLE=join HELLO_PORT="$port" HELLO_TOKEN=howto-guest HELLO_LATENCY=120 PART=second)
	harness_wait_all 60 "$host" "$guest"
	expect "$GUEST_LOG" "^GUEST_BACK_IN_PLACE" "the returning player did not find their square where it stood"
	expect "$HOST_LOG" "^HOST_GUEST_MOVES_AGAIN" "the returning player could not move their square"
	expect "$HOST_LOG" "^HOST_DONE" "the host did not finish"
	expect "$GUEST_LOG" "^GUEST_DONE" "the guest did not finish"
	expect_absent "$HOST_LOG" "_FAIL|_REFUSED|SCRIPT ERROR|^ERROR" "the host reported an error"
	expect_absent "$GUEST_LOG" "_FAIL|SCRIPT ERROR|^ERROR" "the guest reported an error"
}
