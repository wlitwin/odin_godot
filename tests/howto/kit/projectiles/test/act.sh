# The host fires at the guest and hits it; the guest fires back and hits the
# host. Both windows see the bullets fly and disappear, and both hit counts.
act() {
	two_windows "$1" || return 1
	expect "$HOST_LOG" "^HOST_HIT_THE_GUEST" "the host's bullet did not hit the guest"
	expect "$GUEST_LOG" "^GUEST_HIT_THE_HOST" "the guest's bullet did not hit the host"
	for log in "$HOST_LOG" "$GUEST_LOG"; do
		expect "$log" "_SAW_BULLET_MOVE" "a window did not see a bullet fly"
		expect "$log" "_BULLET_GONE" "a window kept a bullet that had hit"
		expect "$log" "_WAS_HIT" "a window did not show its own square hit"
	done
}
