# The host kicks the ball. Both windows draw it flying to the right wall,
# coming back and coming to rest, and they agree on where it rests.
act() {
	two_windows "$1" || return 1
	expect "$GUEST_LOG" "^GUEST_BALL_AT_START" "the guest did not draw the ball where it starts"
	expect "$HOST_LOG" "^HOST_KICKED" "walking into the ball did not move it"
	expect "$GUEST_LOG" "^GUEST_KICKED" "the guest did not see the ball move"
	expect "$HOST_LOG" "^HOST_CAME_BACK_OFF_THE_WALL rightmost=(59[0-9]|600)$" "the host did not draw the ball reaching the wall and coming back"
	expect "$GUEST_LOG" "^GUEST_CAME_BACK_OFF_THE_WALL rightmost=(59[0-9]|600)$" "the guest did not draw the ball reaching the wall and coming back"
	local host_rest guest_rest
	host_rest=$(grep -m1 "^HOST_RESTS_AT" "$HOST_LOG" | cut -d" " -f2)
	guest_rest=$(grep -m1 "^GUEST_RESTS_AT" "$GUEST_LOG" | cut -d" " -f2)
	if [ -z "$host_rest" ] || [ "$host_rest" != "$guest_rest" ]; then
		echo "  the ball rests at \"$host_rest\" for the host and \"$guest_rest\" for the guest"
		return 1
	fi
	# Kicked at 520 with 8 pixels a tick and a drag of a sixteenth, the ball
	# travels 516 pixels: 80 to the wall and the rest back, less what it gains
	# while the host is still walking into it.
	case "${host_rest%.*}" in
		1[0-9][0-9]) ;;
		*) echo "  the ball rests at $host_rest, expected between 100 and 199"; return 1 ;;
	esac
}
