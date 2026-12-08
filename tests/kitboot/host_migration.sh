# The "host migration by the setting" act of examples/hello_net/run.sh (source
# this file after the harness; ROOT and HARNESS_LOGS are set by then).
#
# The game declares no migration hooks and tags no fields. Its driver ticks the
# Session group's Host Migration, and that alone has to hand the game over:
# the host's process is killed while two guests play, and afterwards both
# guests are still playing, connected to each other, and a square that one of
# them walks moves in both windows.
host_migration_setting() {
	local port="$1"
	local hlog="$HARNESS_LOGS/mig_host.log" alog="$HARNESS_LOGS/mig_walker.log" blog="$HARNESS_LOGS/mig_watcher.log"
	local driver="$ROOT/tests/kitboot/host_migration.gd" killed_file="$HARNESS_LOGS/mig-killed"
	: >"$hlog"; : >"$alog"; : >"$blog"
	rm -f "$killed_file"
	local hp ap bp
	hp=$(HARNESS_DRIVER="$driver" harness_launch host "$hlog" HELLO_ROLE=host HELLO_PORT="$port")
	sleep 2
	ap=$(HARNESS_DRIVER="$driver" harness_launch walker "$alog" HELLO_ROLE=join HELLO_PORT="$port" HELLO_TOKEN=mig-walker KILLED_FILE="$killed_file")
	bp=$(HARNESS_DRIVER="$driver" harness_launch watcher "$blog" HELLO_ROLE=join HELLO_PORT="$port" HELLO_TOKEN=mig-watcher KILLED_FILE="$killed_file")
	harness_ready "$alog" "^WALKER_THREE_PLAYING" 20 "$ap" || { echo "  the first guest never joined"; return 1; }
	harness_ready "$blog" "^WATCHER_THREE_PLAYING" 20 "$bp" || { echo "  the second guest never joined"; return 1; }
	# The host sends its successor a copy of the game every five seconds.
	sleep 8
	kill -9 "$hp" 2>/dev/null
	touch "$killed_file"
	harness_wait_all 45 "$ap" "$bp"

	local log
	for log in "$alog" "$blog"; do
		expect "$log" "_STILL_PLAYING_WITH_TWO" "a guest was not playing with the other guest after the host was lost"
		expect "$log" "_A_SQUARE_MOVED" "the game did not go on: no square moved after the hand-over"
		expect_absent "$log" "_FAIL|SCRIPT ERROR|^ERROR" "a guest reported an error"
	done

	if ((!HARNESS_OK)); then
		echo "  --- walker ---"; tail -n 8 "$alog" | sed 's/^/    /'
		echo "  --- watcher ---"; tail -n 8 "$blog" | sed 's/^/    /'
		return 1
	fi
}
