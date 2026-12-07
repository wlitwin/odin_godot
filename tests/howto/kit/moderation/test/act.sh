# A room for two. A third player is refused because the room is full. The
# host then locks the room and kicks player 2, who ends in the lobby with the
# reason; a new player is refused because the room is locked.
act() {
	local port="$1"
	local member_log="$GUEST_LOG" full_log="$HARNESS_LOGS/full.log" locked_log="$HARNESS_LOGS/locked.log"
	local kick_file="$HARNESS_LOGS/kick-now" done_file="$HARNESS_LOGS/done-now"
	: >"$HOST_LOG"; : >"$member_log"; : >"$full_log"; : >"$locked_log"
	rm -f "$kick_file" "$done_file"
	local host member full locked
	host=$(harness_launch host "$HOST_LOG" HELLO_ROLE=host HELLO_PORT="$port" KICK_FILE="$kick_file" DONE_FILE="$done_file")
	harness_ready "$HOST_LOG" "^HOST_PLAYING" 20 "$host" || return 1
	member=$(harness_launch guest "$member_log" HELLO_ROLE=join HELLO_PORT="$port" HELLO_TOKEN=member PART=member)
	harness_ready "$HOST_LOG" "^HOST_TWO_SQUARES" 20 "$host" || { echo "  the second player never joined"; return 1; }
	full=$(harness_launch guest "$full_log" HELLO_ROLE=join HELLO_PORT="$port" HELLO_TOKEN=third PART=refused)
	harness_ready "$full_log" "^GUEST_REFUSED" 20 "$full" || { echo "  the third player was not refused"; return 1; }
	touch "$kick_file"
	harness_ready "$member_log" "^GUEST_OUT" 20 "$member" || { echo "  the kicked player did not return to the lobby"; return 1; }
	locked=$(harness_launch guest "$locked_log" HELLO_ROLE=join HELLO_PORT="$port" HELLO_TOKEN=fourth PART=refused)
	harness_ready "$locked_log" "^GUEST_REFUSED" 20 "$locked" || { echo "  the fourth player was not refused"; return 1; }
	touch "$done_file"
	harness_wait_all 30 "$host" "$member" "$full" "$locked"
	expect "$full_log" "^GUEST_REFUSED: The room is full" "the third player was not told the room is full"
	expect "$member_log" "^GUEST_OUT: Removed from the room" "the kicked player was not told they were removed"
	expect "$locked_log" "^GUEST_REFUSED: The host locked the room" "the fourth player was not told the room is locked"
	expect "$HOST_LOG" "^HOST_DONE" "the host did not finish"
	expect_absent "$HOST_LOG" "_FAIL|SCRIPT ERROR|^ERROR" "the host reported an error"
	return 0
}
