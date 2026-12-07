# The host hits the guest, the guest hits back, and two requests inside the
# reload time fire one bullet: the counts end at 1 and 2 in both windows.
act() {
	two_windows "$1" || return 1
	expect "$HOST_LOG" "^HOST_COUNTS_1_2" "the hit counts in the host's window are not 1 and 2"
	expect "$HOST_LOG" "^HOST_SAW_A_BULLET" "the host's window never showed a bullet"
	expect "$GUEST_LOG" "^GUEST_SAW_A_BULLET" "the guest's window never showed a bullet"
}
