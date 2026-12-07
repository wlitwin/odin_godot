# The host is started as Ada and the guest as Grace; each window shows both
# names over the right squares.
act() {
	HOST_ENV=(HELLO_NAME=Ada)
	GUEST_ENV=(HELLO_NAME=Grace)
	two_windows "$1" || return 1
	expect "$HOST_LOG" "^HOST_BOTH_NAMES_SHOWN" "the host did not show both names"
	expect "$GUEST_LOG" "^GUEST_BOTH_NAMES_SHOWN" "the guest did not show both names"
}
