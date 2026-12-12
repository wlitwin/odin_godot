extends "res://howto_driver_base.gd"

# Both windows start with no role and show the menu. The host presses Host,
# the guest presses Join; both play and the guest walks. The guest then
# presses Leave and is back at its menu, and the host sees its square go.

var pressed := false
var walked_from := -1

func menu() -> Control:
	return game.get_node_or_null("Menu") as Control

func menu_showing() -> bool:
	return menu() != null and menu().visible

func press(button: String) -> void:
	(game.get_node(button) as Button).pressed.emit()

func step(_now_ms: int) -> bool:
	if not pressed:
		# Nothing is open yet: the menu shows and says what to do.
		if not menu_showing() or status() != "Host a game, or join one." or probe("ready") == 1:
			return false
		say("AT_THE_MENU")
		pressed = true
		press("Menu/Host" if role == "host" else "Menu/Join")
		return false
	if role == "host":
		if ready() and not menu_showing():
			say("HOSTING")
		if said("HOSTING") and (game.get_node("Player2") as Node2D).visible:
			say("GUEST_ARRIVED")
		if said("GUEST_ARRIVED") and not (game.get_node("Player2") as Node2D).visible:
			say("GUEST_LEFT")
			return true
		return false
	if not said("BACK_AT_THE_MENU"):
		if ready() and not menu_showing():
			say("JOINED")
			if walked_from < 0:
				walked_from = probe("x")
			game.call("move", -1)
			if walked_from - probe("x") > 30:
				say("WALKED")
				game.call("move", 0)
				press("Leave")
		elif said("WALKED") and menu_showing() and probe("ready") != 1:
			say("BACK_AT_THE_MENU")
		return false
	return true
