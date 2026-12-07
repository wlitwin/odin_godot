# Both windows ask for the flag at the same moment. The host holds it. The
# guest's window shows the guest's color at once, then the host's, with the
# reason on its hint line.
act() {
	local port="$1" go="$HARNESS_LOGS/go-now"
	rm -f "$go"
	: >"$HOST_LOG"; : >"$GUEST_LOG"
	local host guest
	host=$(harness_launch host "$HOST_LOG" HELLO_ROLE=host HELLO_PORT="$port" HELLO_LATENCY=120 GO_FILE="$go")
	harness_ready "$HOST_LOG" "^HOST_PLAYING" 20 "$host" || return 1
	guest=$(harness_launch guest "$GUEST_LOG" HELLO_ROLE=join HELLO_PORT="$port" HELLO_LATENCY=120 HELLO_TOKEN=howto-guest GO_FILE="$go")
	harness_ready "$GUEST_LOG" "^GUEST_SEES_THE_FLAG" 20 "$guest" || { echo "  the guest never saw the flag"; return 1; }
	harness_ready "$HOST_LOG" "^HOST_SEES_THE_FLAG" 20 "$host" || { echo "  the host never saw the guest"; return 1; }
	touch "$go"
	harness_wait_all 40 "$host" "$guest"
	expect "$HOST_LOG" "^HOST_HOLDS_THE_FLAG" "the host did not get the flag"
	expect "$GUEST_LOG" "^GUEST_SHOWED_OWN_COLOR_AT_ONCE" "the guest's window did not show its own claim at once"
	expect "$GUEST_LOG" "^GUEST_PUT_BACK_TO_THE_HOST" "the guest's window was not put back to the host's values"
	expect "$GUEST_LOG" "^GUEST_TOLD_WHY" "the guest was not told why"
	expect "$HOST_LOG" "^HOST_DONE" "the host did not finish"
	expect "$GUEST_LOG" "^GUEST_DONE" "the guest did not finish"
	expect_absent "$HOST_LOG" "_FAIL|SCRIPT ERROR|^ERROR" "the host reported an error"
	expect_absent "$GUEST_LOG" "_FAIL|SCRIPT ERROR|^ERROR" "the guest reported an error"
	return 0
}
