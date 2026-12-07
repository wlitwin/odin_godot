# The host picks the ball up and carries it; the guest takes it from the host
# and carries it away. Both windows show the ball above the square that holds it.
act() {
	two_windows "$1" || return 1
	expect "$HOST_LOG" "^HOST_CARRIED_IT" "the ball did not ride the host's square"
	expect "$GUEST_LOG" "^GUEST_BALL_RIDES_HOST" "the guest did not see the host carry the ball"
	expect "$GUEST_LOG" "^GUEST_CARRIED_IT" "the guest could not take the ball and carry it"
	expect "$HOST_LOG" "^HOST_BALL_RIDES_GUEST" "the host did not see the guest carry the ball"
}
