# The host takes the coin. A hand-over asked from far away changes nothing;
# next to the guest it moves the coin into the guest's bag in both windows.
act() {
	two_windows "$1" || return 1
	expect "$HOST_LOG" "^HOST_TOOK_THE_COIN" "the host could not take the coin"
	expect "$HOST_LOG" "^HOST_FAR_GIVE_REFUSED" "a hand-over from far away was not refused"
	expect "$HOST_LOG" "^HOST_GAVE_THE_COIN" "the host could not give the coin"
	expect "$GUEST_LOG" "^GUEST_GOT_THE_COIN" "the guest did not receive the coin"
}
