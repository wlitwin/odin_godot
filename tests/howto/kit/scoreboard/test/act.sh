# The guest stands on the hill and scores a point a second; the host stays
# off it. Both scoreboards show the guest's points and none for the host.
act() {
	HOST_ENV=(HELLO_NAME=Ada)
	GUEST_ENV=(HELLO_NAME=Grace)
	two_windows "$1" || return 1
	expect "$HOST_LOG" "^HOST_BOARD_SHOWS_GUEST_POINTS" "the host's scoreboard did not show the guest's points"
	expect "$GUEST_LOG" "^GUEST_BOARD_SHOWS_GUEST_POINTS" "the guest's scoreboard did not show its points"
}
