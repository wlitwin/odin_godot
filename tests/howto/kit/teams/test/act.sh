# Two players are put on different teams: each window shows a red square on
# the left and a blue one on the right, and the two windows are on different
# teams.
act() {
	two_windows "$1" || return 1
	expect "$HOST_LOG" "^HOST_ONE_RED_LEFT_ONE_BLUE_RIGHT team=0" "the host is not on team 0 with the squares on their sides"
	expect "$GUEST_LOG" "^GUEST_ONE_RED_LEFT_ONE_BLUE_RIGHT team=1" "the guest is not on team 1 with the squares on their sides"
}
