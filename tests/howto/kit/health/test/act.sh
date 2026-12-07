# The guest walks into the lava: both windows show its health fall, the host
# respawns it, the guest's window moves its square back to its spawn point
# with full health, and the host shows it there.
act() {
	two_windows "$1" || return 1
	expect "$GUEST_LOG" "^GUEST_HURT" "the guest's square took no damage in the lava"
	expect "$GUEST_LOG" "^GUEST_BACK_AT_SPAWN_WITH_HEALTH" "the guest's square did not respawn at its spawn point"
	expect "$HOST_LOG" "^HOST_SAW_GUEST_HURT" "the host did not show the guest's health fall"
	expect "$HOST_LOG" "^HOST_SAW_GUEST_BACK_AT_SPAWN" "the host did not show the guest back at its spawn point"
}
