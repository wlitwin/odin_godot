#!/usr/bin/env bash
# Two headless windows of the game: the guest walks right and the host must
# see its square move. Prints HELLO_TEST_OK or HELLO_TEST_FAIL.
#
#   bash tests/run.sh
set -uo pipefail
cd "$(dirname "$0")/.."

HARNESS_DRIVER="tests/two_windows.gd"
source "${HARNESS:-addons/odin_godot/template/test/harness.sh}"

# Build the scripts and let Godot find the extension once.
[[ -n "${SKIP_BUILD:-}" ]] || harness_build || exit 1

walk() {
	local port="$1" host_log="$HARNESS_LOGS/host.log" guest_log="$HARNESS_LOGS/guest.log"
	local host guest

	# The host first; the guest once the host's log says it is up. Both behind
	# 120 ms of simulated latency, because a perfect connection hides mistakes.
	host=$(harness_launch host "$host_log" HELLO_ROLE=host HELLO_PORT="$port" HELLO_LATENCY=120)
	harness_ready "$host_log" "^HOST_PLAYING" 10 "$host" || return 1
	guest=$(harness_launch guest "$guest_log" HELLO_ROLE=join HELLO_PORT="$port" HELLO_LATENCY=120)
	harness_wait_all 40 "$host" "$guest"

	expect "$guest_log" "^GUEST_WALKED_RIGHT" "the guest's square did not walk"
	expect "$host_log" "^HOST_SAW_GUEST_WALK" "the host did not see the guest's square move"
	expect_absent "$host_log" "_FAIL|SCRIPT ERROR" "the host reported an error"
	expect_absent "$guest_log" "_FAIL|SCRIPT ERROR" "the guest reported an error"
}

# Up to three tries, each on a fresh port, in case a port is taken.
harness_act "the guest walks and the host sees it" 3 walk
harness_verdict HELLO_TEST
