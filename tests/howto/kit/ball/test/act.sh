# Both players ask for the free ball at the same time and exactly one gets
# it. The other takes it away, carries it to a corner and puts it down. Both
# scoreboards show points for both players.
act() {
	HOST_ENV=(HELLO_NAME=Ada)
	GUEST_ENV=(HELLO_NAME=Grace)
	two_windows "$1" || return 1
	local firsts
	firsts=$(cat "$HOST_LOG" "$GUEST_LOG" | grep -c "_HELD_BY_SOMEONE first=me")
	if [[ "$firsts" -ne 1 ]]; then
		echo "  FAIL: $firsts windows believe they got the free ball (want exactly 1)"
		HARNESS_OK=0
	fi
	cat "$HOST_LOG" "$GUEST_LOG" | grep -q "_TOOK_IT" || { echo "  FAIL: nobody took the ball from its holder"; HARNESS_OK=0; }
	cat "$HOST_LOG" "$GUEST_LOG" | grep -q "_BALL_STAYED" || { echo "  FAIL: the ball did not stay where it was put down"; HARNESS_OK=0; }
	cat "$HOST_LOG" "$GUEST_LOG" | grep -q "_SAW_IT_PUT_DOWN" || { echo "  FAIL: the other window did not see the ball put down"; HARNESS_OK=0; }
	# The ball rests at the same place in both windows.
	local here there
	here=$(sed -n 's/^HOST_RESTS //p' "$HOST_LOG" | tail -n 1)
	there=$(sed -n 's/^GUEST_RESTS //p' "$GUEST_LOG" | tail -n 1)
	if ! awk -v a="$here" -v b="$there" 'BEGIN { n = split(a, p, " "); m = split(b, q, " "); dx = p[1] - q[1]; dy = p[2] - q[2]; exit !(n == 2 && m == 2 && dx * dx + dy * dy <= 1.0) }'; then
		echo "  FAIL: the ball rests at ($here) in the host's window and at ($there) in the guest's"
		HARNESS_OK=0
	fi
	expect "$HOST_LOG" "^HOST_BOTH_HAVE_POINTS" "the host's scoreboard did not show points for both"
	expect "$GUEST_LOG" "^GUEST_BOTH_HAVE_POINTS" "the guest's scoreboard did not show points for both"
}
