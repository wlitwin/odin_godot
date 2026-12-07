# The host's creature walks from the middle to the nearest square. Both
# windows see it arrive, and the guest sees it move without jumps.
act() {
	two_windows "$1" || return 1
	for log in "$HOST_LOG" "$GUEST_LOG"; do
		expect "$log" "_CHASER_LEFT_THE_MIDDLE" "a window never saw the creature move"
		expect "$log" "_CHASER_REACHED_A_SQUARE" "a window never saw the creature reach a square"
	done
	expect "$GUEST_LOG" "^GUEST_SMOOTH" "the guest saw the creature jump"
}
