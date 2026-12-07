# The page's test file runs with `odin test` against the starter's rules: four
# tests, all passing, with no Godot process.
act() {
	local log="$HARNESS_LOGS/odin_test.log"
	if ! (cd "$HARNESS_PROJ" && odin test shared/game -collection:godot="$ROOT") >"$log" 2>&1; then
		tail -n 30 "$log"
		echo "  FAIL: the rules tests did not pass"
		HARNESS_OK=0
		return 1
	fi
	expect "$log" "4 tests? .*successful|All 4 tests passed|4/4" "odin test did not report four passing tests"
	grep -E "test|pass|success" "$log" | tail -n 3
	return 0
}
