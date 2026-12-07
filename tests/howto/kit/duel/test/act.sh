# The host shoots the guest four times. The guest loses its health, respawns
# on its spawn point with full health, and both scoreboards show the host's
# kill.
act() {
	HOST_ENV=(HELLO_NAME=Ada)
	GUEST_ENV=(HELLO_NAME=Grace)
	two_windows "$1" || return 1
	expect "$HOST_LOG" "^HOST_SAW_GUEST_HURT" "the host did not see the guest lose health"
	expect "$HOST_LOG" "^HOST_SAW_GUEST_RESPAWN" "the host did not see the guest respawn"
	expect "$GUEST_LOG" "^GUEST_RESPAWNED_AT_SPAWN_POINT" "the guest did not respawn on its spawn point with full health"
	expect "$HOST_LOG" "^HOST_BOARD_SHOWS_ONE_KILL" "the host's scoreboard did not show the kill"
	expect "$GUEST_LOG" "^GUEST_BOARD_SHOWS_ONE_KILL" "the guest's scoreboard did not show the kill"
}
