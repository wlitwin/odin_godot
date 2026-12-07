# Both squares walk to the same spot from different sides; each window's
# camera ends on its own square.
act() {
	two_windows "$1" || return 1
	expect "$HOST_LOG" "^HOST_CAMERA_ON_MY_SQUARE" "the host's camera did not follow its square"
	expect "$GUEST_LOG" "^GUEST_CAMERA_ON_MY_SQUARE" "the guest's camera did not follow its square"
}
