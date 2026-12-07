# Three players; the host's process is killed after twelve seconds. One guest
# becomes the host and keeps the old host's count of seconds; the other
# rejoins it and sees the new host's square move.
act() {
	local port="$1" second_log="$HARNESS_LOGS/guest2.log" done_file="$HARNESS_LOGS/done-now"
	rm -f "$done_file"
	: >"$HOST_LOG"; : >"$GUEST_LOG"; : >"$second_log"
	local host first second
	host=$(harness_launch host "$HOST_LOG" HELLO_ROLE=host HELLO_PORT="$port" HELLO_NAME=Ada DONE_FILE="$done_file")
	harness_ready "$HOST_LOG" "^HOST_PLAYING" 20 "$host" || return 1
	first=$(harness_launch guest "$GUEST_LOG" HELLO_ROLE=join HELLO_PORT="$port" HELLO_NAME=Grace HELLO_TOKEN=grace DONE_FILE="$done_file")
	second=$(harness_launch guest "$second_log" HELLO_ROLE=join HELLO_PORT="$port" HELLO_NAME=Lin HELLO_TOKEN=lin DONE_FILE="$done_file")
	harness_ready "$HOST_LOG" "^HOST_THREE_SQUARES" 20 "$host" || { echo "  the guests never joined"; return 1; }
	harness_ready "$HOST_LOG" "^HOST_TWELVE_SECONDS" 40 "$host" || { echo "  the host never reached twelve seconds"; return 1; }
	kill -9 "$host" 2>/dev/null
	local deadline=$((SECONDS + 45))
	while ((SECONDS < deadline)); do
		cat "$GUEST_LOG" "$second_log" | grep -q "_SEES_THE_NEW_HOST_MOVE" && break
		sleep 0.3
	done
	touch "$done_file"
	harness_wait_all 20 "$first" "$second"
	local both
	both=$(cat "$GUEST_LOG" "$second_log")
	local hosts
	hosts=$(grep -c "_TOOK_OVER" <<<"$both")
	if [[ "$hosts" -ne 1 ]]; then
		echo "  FAIL: $hosts guests became the host (want exactly 1)"
		HARNESS_OK=0
	fi
	grep -q "_COUNT_CARRIED_ON" <<<"$both" || { echo "  FAIL: the new host did not carry on the old host's count"; HARNESS_OK=0; }
	grep -q "_OTHER_GUEST_REJOINED" <<<"$both" || { echo "  FAIL: the other guest did not rejoin the new host"; HARNESS_OK=0; }
	grep -q "_TOLD_IT_IS_REJOINING" <<<"$both" || { echo "  FAIL: the rejoining guest was not told what was happening"; HARNESS_OK=0; }
	grep -q "_SEES_THE_NEW_HOST_MOVE" <<<"$both" || { echo "  FAIL: the rejoined guest did not see the new host move"; HARNESS_OK=0; }
	expect_absent "$GUEST_LOG" "_FAIL|SCRIPT ERROR" "the first guest reported an error"
	expect_absent "$second_log" "_FAIL|SCRIPT ERROR" "the second guest reported an error"
}
