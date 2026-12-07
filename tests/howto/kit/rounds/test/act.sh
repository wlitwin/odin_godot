# The host runs two-second rounds. Both windows show the clock, both squares
# stand still during the pause between rounds and move again in the next
# round. The guest joins during a pause and shows the clock at once.
act() {
	GUEST_AFTER=HOST_ROUND_OVER two_windows "$1" || return 1
	for log in "$HOST_LOG" "$GUEST_LOG"; do
		expect "$log" "_CLOCK_SHOWN" "a window never showed the clock"
		expect "$log" "_STOOD_STILL" "a square moved during the pause"
		expect "$log" "_MOVED_AGAIN" "a square did not move in the next round"
	done
}
