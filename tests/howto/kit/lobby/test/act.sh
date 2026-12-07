# In the lobby the host's Start does nothing until both players have said
# they are ready; then the game starts with two squares.
act() {
	GUEST_AFTER=HOST_IN_LOBBY two_windows "$1" || return 1
	expect "$HOST_LOG" "^HOST_START_REFUSED_NOBODY_READY" "the host never tried to start early"
	expect "$HOST_LOG" "^HOST_START_REFUSED_GUEST_NOT_READY" "the game started before the guest was ready"
	expect "$GUEST_LOG" "^GUEST_SAID_READY" "the guest never said it was ready"
	expect "$HOST_LOG" "^HOST_ONE_LAMP_LIT" "the host's player list did not show one ready and one waiting player"
	expect "$GUEST_LOG" "^GUEST_ONE_LAMP_LIT" "the guest's player list did not show one ready and one waiting player"
	expect "$HOST_LOG" "^HOST_PLAYING_WITH_TWO_SQUARES" "the host did not start the game"
	expect "$GUEST_LOG" "^GUEST_PLAYING_WITH_TWO_SQUARES" "the guest did not enter the game"
}
