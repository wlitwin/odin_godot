# The host walks into a wall, leans on it, then takes the coin. Both windows
# hear exactly one bump and one pickup.
act() {
	two_windows "$1" || return 1
	local log count
	for log in "$HOST_LOG" "$GUEST_LOG"; do
		count=$(grep -c "_HEARD_BUMP" "$log")
		if [[ "$count" -ne 1 ]]; then
			echo "  FAIL: $(basename "$log") heard $count bumps (want 1)"
			HARNESS_OK=0
		fi
		count=$(grep -c "_HEARD_PICKUP" "$log")
		if [[ "$count" -ne 1 ]]; then
			echo "  FAIL: $(basename "$log") heard $count pickups (want 1)"
			HARNESS_OK=0
		fi
	done
}
