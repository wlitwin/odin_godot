# The host takes the coin, the coin comes back about three seconds later and
# the host takes it again. The guest sees the coin gone and then two coins in
# the host's bag.
act() {
	two_windows "$1" || return 1
	expect "$HOST_LOG" "^HOST_TOOK_THE_COIN" "the host could not take the coin"
	expect "$HOST_LOG" "^HOST_COIN_CAME_BACK after_ms=(2[5-9]|3[0-9])[0-9][0-9]$" "the coin did not come back after about three seconds"
	expect "$HOST_LOG" "^HOST_TOOK_IT_AGAIN" "the host could not take the coin a second time"
	expect "$GUEST_LOG" "^GUEST_SAW_COIN_GONE" "the guest did not see the coin gone"
	expect "$GUEST_LOG" "^GUEST_SAW_SECOND_COIN_TAKEN" "the guest did not see the second coin taken"
}
