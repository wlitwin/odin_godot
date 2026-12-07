# The host gives one coin to the guest and then collects three and wins. Both
# windows show the same bags and the same winner, and nothing can be taken
# after the win.
act() {
	two_windows "$1" || return 1
	expect "$HOST_LOG" "^HOST_GAVE_ONE" "the host could not give a coin away"
	expect "$GUEST_LOG" "^GUEST_WAS_GIVEN_A_COIN" "the guest did not receive the coin"
	expect "$HOST_LOG" "^HOST_STATUS_SAYS_PLAYER_1_WINS bags=3/1" "the host's window did not show the win with bags 3 and 1"
	expect "$GUEST_LOG" "^GUEST_STATUS_SAYS_PLAYER_1_WINS bags=3/1" "the guest's window did not show the win with bags 3 and 1"
	expect "$HOST_LOG" "^HOST_NO_TAKING_AFTER_THE_WIN" "a coin could be taken after the win"
}
