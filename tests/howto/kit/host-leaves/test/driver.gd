extends "res://howto_driver_base.gd"

# The guest joins with the lobby's Join button. Then the host's process is
# killed. The guest ends up back in the lobby, with no squares left and the
# status line saying why.

const MENU := 0 # kboot.Boot_Phase.Menu
var pressed_join := false

func step(_now_ms: int) -> bool:
	if role == "host":
		# The act kills this process; until then it only has to stay up.
		if playing() and nodes_with_script("player.odin").size() == 2:
			say("TWO_SQUARES")
		return false
	if not pressed_join:
		pressed_join = true
		game.call("on_join")
	if playing() and nodes_with_script("player.odin").size() == 2:
		say("TWO_SQUARES")
	if not said("TWO_SQUARES"):
		return false
	if int(game.call("probe_phase")) == MENU and nodes_with_script("player.odin").is_empty():
		say("BACK_IN_THE_MENU")
		if texts_in("Lobby").has("The host left the game"):
			say("STATUS_SAYS_WHY")
	return said("BACK_IN_THE_MENU") and said("STATUS_SAYS_WHY")
