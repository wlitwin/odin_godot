# The "host lost" act, shared by examples/hello_net/run.sh and
# examples/hello_sim/run.sh (source this file after the harness; ROOT and
# HARNESS_LOGS are set by then).
#
# The host's process is killed while a guest plays. Neither game has migration
# hooks or a host_left hook, so Kit itself has to end the guest's run: back to
# the lobby with the world cleared and the reason on the status line. The
# guest was started with HELLO_ROLE=join and must not try to join again by
# itself. A second host then starts on the same port, and the guest joins it
# from that lobby, in the same process: its square walks and the new host
# sees it walk, so the guest plays in the new game and does not merely sit in
# it. For hello_sim that needs the simulation lane set up again, because the
# old one followed the first host's ticks.
host_lost() {
	local port="$1"
	local hlog="$HARNESS_LOGS/lost_host.log" glog="$HARNESS_LOGS/lost_guest.log" slog="$HARNESS_LOGS/lost_second.log"
	local driver="$ROOT/tests/kitboot/host_lost.gd" join_file="$HARNESS_LOGS/lost-join-now"
	: >"$hlog"; : >"$glog"; : >"$slog"
	rm -f "$join_file"
	local hp gp sp killed
	hp=$(HARNESS_DRIVER="$driver" harness_launch host "$hlog" HELLO_ROLE=host HELLO_PORT="$port")
	harness_ready "$hlog" "^HOST_PLAYING" 10 "$hp" || { echo "  port $port: host never started"; return 1; }
	gp=$(HARNESS_DRIVER="$driver" harness_launch guest "$glog" HELLO_ROLE=join HELLO_PORT="$port" HELLO_TOKEN=lost-guest JOIN_FILE="$join_file")
	harness_ready "$glog" "^GUEST_TWO_SQUARES" 15 "$gp" || { echo "  the guest never joined"; tail -n 10 "$glog" | sed 's/^/    /'; return 1; }
	kill -9 "$hp" 2>/dev/null
	killed=$SECONDS
	if harness_ready "$glog" "^GUEST_BACK_IN_THE_MENU" 30 "$gp"; then
		echo "  the guest was back in the lobby $((SECONDS - killed))s after the host was killed"
		sp=$(HARNESS_DRIVER="$driver" harness_launch second "$slog" HELLO_ROLE=host HELLO_PORT="$port" HELLO_TOKEN=lost-second)
		harness_ready "$slog" "^SECOND_PLAYING" 10 "$sp" || echo "  the second host never started"
		touch "$join_file"
		harness_wait_all 30 "$gp" "$sp"
	else
		harness_wait_all 5 "$gp"
	fi

	expect "$glog" "^GUEST_BACK_IN_THE_MENU" "the guest did not return to a complete lobby after the host was lost"
	expect "$glog" "^GUEST_REJOINED" "the guest could not join a new host from that lobby"
	expect "$slog" "^SECOND_GUEST_ARRIVED" "the new host never showed the guest's square"
	expect "$glog" "^GUEST_WALKED" "the guest's square did not move in the new game"
	expect "$slog" "^SECOND_SAW_THE_WALK" "the new host did not see the guest's square move"
	expect_absent "$glog" "_FAIL|SCRIPT ERROR|^ERROR" "the guest reported an error"
	expect_absent "$slog" "_FAIL|SCRIPT ERROR|^ERROR" "the new host reported an error"

	if ((!HARNESS_OK)); then
		echo "  --- guest ---"; tail -n 12 "$glog" | sed 's/^/    /'
		echo "  --- second ---"; tail -n 8 "$slog" | sed 's/^/    /'
		return 1
	fi
}
