# The host takes the coin three times; each take is worth one to three by
# chance. Both windows must show the same three amounts.
act() {
	two_windows "$1" || return 1
	local here there
	here=$(sed -n 's/^HOST_BAG //p' "$HOST_LOG" | tr '\n' ' ')
	there=$(sed -n 's/^GUEST_BAG //p' "$GUEST_LOG" | tr '\n' ' ')
	if [[ -z "$here" || "$here" != "$there" ]]; then
		echo "  FAIL: the host's bag went ($here) in its own window and ($there) in the guest's"
		HARNESS_OK=0
	fi
	echo "  the draws gave the bag: $here"
}
