# A guest joins and closes its window. The host fades the guest's square and
# removes it two seconds later. A second window joins with the same token: it
# is seat 2 again and gets a new square.
act() {
	local port="$1" second_log="$HARNESS_LOGS/guest2.log"
	: >"$HOST_LOG"; : >"$GUEST_LOG"; : >"$second_log"
	local host first second
	host=$(harness_launch host "$HOST_LOG" HELLO_ROLE=host HELLO_PORT="$port")
	harness_ready "$HOST_LOG" "^HOST_PLAYING" 20 "$host" || return 1
	first=$(harness_launch guest "$GUEST_LOG" HELLO_ROLE=join HELLO_PORT="$port" HELLO_TOKEN=returning LEAVE=1)
	harness_ready "$HOST_LOG" "^HOST_SQUARE_REMOVED" 30 "$host" || {
		echo "  the host never removed the absent player's square"
		return 1
	}
	second=$(harness_launch guest "$second_log" HELLO_ROLE=join HELLO_PORT="$port" HELLO_TOKEN=returning)
	harness_wait_all 40 "$host" "$second"
	expect "$GUEST_LOG" "^GUEST_LEAVING" "the first guest never left"
	expect "$HOST_LOG" "^HOST_SQUARE_FADED" "the host did not fade the absent player's square"
	expect "$HOST_LOG" "^HOST_TWO_SQUARES_AGAIN" "the returning player got no square"
	expect "$second_log" "^GUEST_TWO_SQUARES seat=2" "the returning player did not get seat 2 and a square"
	expect "$HOST_LOG" "^HOST_DONE" "the host did not finish"
	expect_absent "$HOST_LOG" "_FAIL|SCRIPT ERROR|^ERROR" "the host reported an error"
	expect_absent "$second_log" "_FAIL|SCRIPT ERROR|^ERROR" "the returning guest reported an error"
	return 0
}
