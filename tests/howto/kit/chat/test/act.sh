# The guest joins as Grace and says hello. Both windows show the host's
# "Grace joined" line and the guest's line as "Grace: hello from Grace".
act() {
	HOST_ENV=(HELLO_NAME=Ada)
	GUEST_ENV=(HELLO_NAME=Grace)
	two_windows "$1" || return 1
	for log in "$HOST_LOG" "$GUEST_LOG"; do
		expect "$log" "_SAW_JOIN_LINE" "a window did not show the join announcement"
		expect "$log" "_SAW_CHAT_LINE Grace: hello from Grace" "a window did not show the guest's chat line"
	done
}
