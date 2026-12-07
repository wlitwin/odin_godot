# The host puts three coins down and its square takes one. The guest joins
# after that and must show the host's count at once. Then the guest's square
# takes a coin: the host counts it, a new coin appears, and both windows show
# both counts.
act() {
	GUEST_AFTER=HOST_TOOK_A_COIN two_windows "$1" || return 1
	expect "$HOST_LOG" "^HOST_THREE_COINS" "the host never had three coins on the floor"
	expect "$GUEST_LOG" "^GUEST_THREE_COINS" "the guest never saw three coins"
	expect "$GUEST_LOG" "^GUEST_SAW_COUNT_AT_SPAWN" "the guest did not show the count the host's square arrived with"
	expect "$GUEST_LOG" "^GUEST_TOOK_A_COIN" "the guest's square took no coin"
	expect "$HOST_LOG" "^HOST_BOTH_COUNTS_SHOWN" "the host never showed the guest's count"
	expect "$GUEST_LOG" "^GUEST_BOTH_COUNTS_SHOWN" "the guest never showed both counts"
}
