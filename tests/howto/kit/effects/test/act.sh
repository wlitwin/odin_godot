# The guest waves: the burst plays on the guest's square in both windows and
# never on the host's square.
act() {
	two_windows "$1" || return 1
	expect "$HOST_LOG" "^HOST_SAW_WAVE" "the host did not show the guest's wave"
	expect "$GUEST_LOG" "^GUEST_SAW_WAVE" "the guest did not show its own wave"
}
