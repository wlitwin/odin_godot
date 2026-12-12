# Two windows start with no role and show the menu. One hosts and one joins
# from it; the guest walks, leaves, and is back at its menu.
act() {
	local port="$1"
	: >"$HOST_LOG"; : >"$GUEST_LOG"
	local host guest
	host=$(harness_launch host "$HOST_LOG" REPLAY_STARTER_PORT="$port")
	harness_ready "$HOST_LOG" "^HOST_HOSTING" 20 "$host" || { echo "  the host never hosted from its menu"; return 1; }
	guest=$(harness_launch guest "$GUEST_LOG" REPLAY_STARTER_PORT="$port")
	harness_wait_all 60 "$host" "$guest"
	expect "$HOST_LOG" "^HOST_AT_THE_MENU" "the host did not start at the menu"
	expect "$GUEST_LOG" "^GUEST_AT_THE_MENU" "the guest did not start at the menu"
	expect "$GUEST_LOG" "^GUEST_JOINED" "the guest could not join from its menu"
	expect "$HOST_LOG" "^HOST_GUEST_ARRIVED" "the host never saw the guest"
	expect "$GUEST_LOG" "^GUEST_WALKED" "the guest could not move after joining"
	expect "$GUEST_LOG" "^GUEST_BACK_AT_THE_MENU" "the guest did not return to its menu after leaving"
	expect "$HOST_LOG" "^HOST_GUEST_LEFT" "the host did not see the guest leave"
	expect "$HOST_LOG" "^HOST_DONE" "the host did not finish"
	expect "$GUEST_LOG" "^GUEST_DONE" "the guest did not finish"
	expect_absent "$HOST_LOG" "_FAIL|SCRIPT ERROR|^ERROR|REPLAY_STARTER_ERROR" "the host reported an error"
	expect_absent "$GUEST_LOG" "_FAIL|SCRIPT ERROR|^ERROR|REPLAY_STARTER_ERROR" "the guest reported an error"
}
