# Three players. Grace nudges Lin, who is next to her: only Lin's window says
# "Grace nudged you". Then the host nudges Grace: only Grace's window says
# "Ada nudged you".
act() {
	local port="$1"
	local grace_log="$GUEST_LOG" lin_log="$HARNESS_LOGS/lin.log"
	local lin_file="$HARNESS_LOGS/lin-was-nudged" done_file="$HARNESS_LOGS/done-now"
	rm -f "$lin_file" "$done_file"
	: >"$HOST_LOG"; : >"$grace_log"; : >"$lin_log"
	local files=(LIN_FILE="$lin_file" DONE_FILE="$done_file")
	local host grace lin
	host=$(harness_launch host "$HOST_LOG" HELLO_ROLE=host HELLO_PORT="$port" HELLO_NAME=Ada "${files[@]}")
	harness_ready "$HOST_LOG" "^HOST_PLAYING" 20 "$host" || return 1
	grace=$(harness_launch guest "$grace_log" HELLO_ROLE=join HELLO_PORT="$port" HELLO_NAME=Grace HELLO_TOKEN=grace PART=grace "${files[@]}")
	harness_ready "$grace_log" "^GUEST_PLAYING" 20 "$grace" || { echo "  Grace never joined"; return 1; }
	lin=$(harness_launch guest "$lin_log" HELLO_ROLE=join HELLO_PORT="$port" HELLO_NAME=Lin HELLO_TOKEN=lin PART=lin "${files[@]}")
	harness_ready "$grace_log" "^GUEST_HINT: Ada nudged you" 40 "$grace" || { echo "  Grace was never nudged by the host"; touch "$done_file"; return 1; }
	touch "$done_file"
	harness_wait_all 30 "$host" "$grace" "$lin"
	expect "$lin_log" "^GUEST_HINT: Grace nudged you" "Lin was not told that Grace nudged her"
	expect "$grace_log" "^GUEST_HINT: Ada nudged you" "Grace was not told that Ada nudged her"
	expect_absent "$HOST_LOG" "^HOST_HINT" "the host was shown a nudge that was not for it"
	expect_absent "$lin_log" "^GUEST_HINT: Ada" "Lin was shown the host's nudge to Grace"
	expect_absent "$grace_log" "^GUEST_HINT: Grace" "Grace was shown her own nudge"
	expect_absent "$HOST_LOG" "_FAIL|SCRIPT ERROR|^ERROR" "the host reported an error"
	return 0
}
