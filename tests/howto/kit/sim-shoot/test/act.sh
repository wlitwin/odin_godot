# The guest fires five beams at the host's moving square, each when its own
# window shows the square on the line. With 120 ms of latency each way the
# server has that square some 50 pixels further on by then; it counts the hits
# against where the guest saw it.
act() {
	two_windows "$1" || return 1
	local hits
	hits=$(sed -n 's/^GUEST_HITS \([0-9]*\) of .*/\1/p' "$GUEST_LOG" | tail -n 1)
	if [[ -z "$hits" || "$hits" -lt 4 ]]; then
		echo "  FAIL: ${hits:-no} of 5 beams that were on target in the guest's window were counted as hits"
		HARNESS_OK=0
	fi
}
