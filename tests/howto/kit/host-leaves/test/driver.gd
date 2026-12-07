extends "res://howto_driver_base.gd"

# The host's process is killed while the guest plays. The guest, which was
# started with --role=join, ends up in the lobby with no squares left and the
# game's own words on the status line. It then presses Host in that lobby and
# plays a new game of its own in the same window.

const MENU := 0 # kboot.Boot_Phase.Menu
const WORDS := "The host is gone. Host a new game, or join another one."
var hosting := false

func configure() -> void:
	timeout_ms = 50000 # the guest notices the loss only when its connection times out

func step(_now_ms: int) -> bool:
	if role == "host":
		# The act kills this process; until then it only has to stay up.
		return false
	if hosting:
		if playing() and nodes_with_script("player.odin").size() == 1:
			say("HOSTS_A_NEW_GAME")
			return true
		return false
	if playing() and nodes_with_script("player.odin").size() == 2:
		say("TWO_SQUARES")
	if not said("TWO_SQUARES"):
		return false
	if int(game.call("probe_phase")) == MENU and nodes_with_script("player.odin").is_empty():
		say("BACK_IN_THE_MENU")
		if texts_in("Lobby").has(WORDS):
			say("STATUS_IN_OWN_WORDS")
			hosting = true
			game.call("on_host")
	return false
