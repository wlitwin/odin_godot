# Two players empty a chest of three gems and a key. The guest joins after the
# first gem is gone and sees that. In the end both windows show an empty
# chest and the same two bags, holding three gems and one key between them.
act() {
	GUEST_AFTER=HOST_TOOK_FIRST_GEM two_windows "$1" || return 1
	expect "$HOST_LOG" "^HOST_CHEST_FULL_AT_START" "the chest did not start with three gems and a key"
	expect "$GUEST_LOG" "^GUEST_SAW_STATE_AT_JOIN" "the guest did not see the chest and the host's bag as they were when it joined"
	expect "$HOST_LOG" "^HOST_ALL_ITEMS_ACCOUNTED_FOR" "the host's window did not end with three gems and one key in the bags"
	expect_same "$HOST_LOG" "$GUEST_LOG" "ALL_ITEMS_ACCOUNTED_FOR bags=.*" "the two windows disagree about the bags"
}
