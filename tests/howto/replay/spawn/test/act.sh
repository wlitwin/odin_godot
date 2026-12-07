# The host plants two flags. Both windows show them where they were planted,
# and both see them go when their time is up.
act() {
	two_windows "$1" || return 1
	expect "$HOST_LOG" "^HOST_TWO_FLAGS" "the host did not see its two flags"
	expect "$GUEST_LOG" "^GUEST_TWO_FLAGS" "the guest did not see the host's two flags"
	expect "$HOST_LOG" "^HOST_FLAGS_GONE" "the flags did not disappear in the host's window"
	expect "$GUEST_LOG" "^GUEST_FLAGS_GONE" "the flags did not disappear in the guest's window"
	# Both windows show the flags at the same places.
	local here there
	here=$(sed -n 's/^HOST_FLAGS_AT //p' "$HOST_LOG" | head -n 1)
	there=$(sed -n 's/^GUEST_FLAGS_AT //p' "$GUEST_LOG" | head -n 1)
	if [[ -z "$here" || "$here" != "$there" ]]; then
		echo "  FAIL: the flags stand at $here in the host's window and at $there in the guest's"
		HARNESS_OK=0
	fi
}
