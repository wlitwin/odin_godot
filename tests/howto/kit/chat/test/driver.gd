extends "res://howto_driver_base.gd"

# The guest joins as Grace and sends a line through the method the chat box
# calls. Both windows show the host's announcement and the guest's line.

var spoke := false

func step(_now_ms: int) -> bool:
	if not playing() or nodes_with_script("player.odin").size() < 2:
		return false
	if role == "guest" and not spoke:
		spoke = true
		game.call("on_chat", "hello from Grace")
	for line in texts_in("Chat"):
		if line.contains("Grace joined"):
			say("SAW_JOIN_LINE")
		if line.contains("hello from Grace"):
			say("SAW_CHAT_LINE " + line)
	return said("SAW_JOIN_LINE") and _said.keys().any(func(key): return str(key).begins_with("SAW_CHAT_LINE"))
