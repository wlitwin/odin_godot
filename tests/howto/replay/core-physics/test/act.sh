# The host's ball pushes the crate, the guest's ball jumps once (a second
# request in the air is refused), falls off the floor and is put back. Both
# windows draw all of it, and at the same tick they draw every body in the
# same place.
SETTINGS=HELLO_PHYSICS

act() {
	two_windows "$1" || return 1
	local log who fact
	for log in "$HOST_LOG" "$GUEST_LOG"; do
		who=HOST
		[ "$log" = "$GUEST_LOG" ] && who=GUEST
		for fact in CRATE_MOVED BALL2_JUMPED BALL2_FELL BALL2_CAME_BACK; do
			expect "$log" "^${who}_${fact}$" "the ${who} window did not draw ${fact}"
		done
		expect "$log" "^${who}_JUMPS2 1$" "the ${who} window does not count exactly one jump for player 2"
	done
	# The lines "<WHO>_AT <tick> crate=... ball1=... ball2=..." of the two
	# windows: every tick both printed must show the same places, and at
	# least two ticks must be common.
	local common=0 tick places theirs
	while read -r _ tick places; do
		theirs=$(grep -m1 "^GUEST_AT $tick " "$GUEST_LOG" | cut -d" " -f3-)
		[ -z "$theirs" ] && continue
		if [ "$places" != "$theirs" ]; then
			echo "  at tick $tick the host drew \"$places\" and the guest \"$theirs\""
			return 1
		fi
		common=$((common + 1))
	done < <(grep "^HOST_AT " "$HOST_LOG")
	if [ "$common" -lt 2 ]; then
		echo "  the windows printed only $common tick(s) in common"
		return 1
	fi
}
