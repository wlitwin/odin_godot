# The host asks from across the room and is refused, walks to the lamp and
# lights it. The guest joins after that, shows the lamp lit, is refused from
# across the room, walks over and switches it off; both windows show it dark.
act() {
	GUEST_AFTER=HOST_LIT two_windows "$1" || return 1
	expect "$HOST_LOG" "^HOST_REFUSED_FAR" "the host's own far request was not refused"
	expect "$GUEST_LOG" "^GUEST_SAW_LIT_AT_SPAWN" "the guest did not show the lamp lit when it arrived"
	expect "$GUEST_LOG" "^GUEST_REFUSED_FAR" "the guest's far request was not refused"
	expect "$GUEST_LOG" "^GUEST_DARK_AGAIN" "the guest could not switch the lamp off"
	expect "$HOST_LOG" "^HOST_DARK_AGAIN" "the host did not see the guest switch the lamp off"
}
