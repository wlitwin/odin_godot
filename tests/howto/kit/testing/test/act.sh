# The page's own test, run the way a reader runs it: tests/run.sh starts two
# windows with the page's driver and prints HELLO_TEST_OK.
act() {
	local log="$HARNESS_LOGS/own_test.log"
	if ! (cd "$HARNESS_PROJ" && HARNESS="$ROOT/build/template/test/harness.sh" SKIP_BUILD=1 HARNESS_PORT_BASE="$1" bash tests/run.sh) >"$log" 2>&1; then
		tail -n 20 "$log"
		echo "  FAIL: the page's test script failed"
		HARNESS_OK=0
		return 1
	fi
	expect "$log" "^HELLO_TEST_OK" "the page's test script did not print HELLO_TEST_OK"
	return 0
}
