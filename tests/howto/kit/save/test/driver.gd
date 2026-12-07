extends "res://howto_driver_base.gd"

# Two runs of the game. PART says which one this window belongs to.
#   empty   before anything is saved: a window removes any earlier file and
#           tries to load from its lobby. Nothing loads, the lobby stays, and
#           its status line says there is no saved game.
#   first   host and guest walk to their places; once the host has counted
#           two seconds of play it saves, and both windows close. The guest
#           cannot save.
#   second  a new host window loads the file from its lobby: both squares
#           stand where they stood, the played seconds are back, and the lobby
#           is hidden, as in any running game. The guest joins with the token
#           it had,
#           finds its square where it left it, and moves it.
#   taken   while the second run's host is up, another window tries to load
#           the same file on the same port: it stays in its lobby, which says
#           that it could not host.

const HOST_PLACE := Vector2(500, 300)
const GUEST_PLACE := Vector2(120, 300)
const GUEST_GOES := Vector2(200, 240)
var part := OS.get_environment("PART")
var asked := false
const MENU := 0 # kboot.Boot_Phase.Menu

func other_square() -> Node2D:
	for player in nodes_with_script("player.odin"):
		if (player as Node2D).position.distance_to(my_position()) > 1.0:
			return player as Node2D
	return null

func chat_says(words: String) -> bool:
	for line in texts_in("Chat"):
		if line.contains(words):
			return true
	return false

func lobby_says(words: String) -> bool:
	return texts_in("Lobby").has(words)

# A load that must fail: the window stays in its lobby with `words` on the
# status line.
func refused(words: String) -> bool:
	if not asked:
		asked = true
		if part == "empty":
			DirAccess.remove_absolute(ProjectSettings.globalize_path("user://hello.save"))
		if bool(game.call("load")):
			say("LOADED_ANYWAY")
	if int(game.call("probe_phase")) == MENU and lobby_says(words) and (game.find_child("Lobby", true, false) as Control).is_visible_in_tree():
		say("STAYED_IN_THE_LOBBY")
		return true
	return false

func step(_now_ms: int) -> bool:
	match part:
		"empty":
			return refused("There is no saved game")
		"taken":
			return refused("Could not host (port taken?)")
		"first":
			return first()
	return second()

func first() -> bool:
	if not playing():
		return false
	if role == "host":
		if not walk_to(HOST_PLACE):
			return false
		var other := other_square()
		if other == null or other.position.distance_to(GUEST_PLACE) > 4.0:
			return false
		# Let the host's own count of played seconds reach two before saving.
		if int(game.call("played")) < 2:
			return false
		if not said("SAVED") and not said("SAVE_REFUSED"):
			say("SAVED" if bool(game.call("save")) else "SAVE_REFUSED")
		return said("SAVED")
	if not walk_to(GUEST_PLACE):
		return false
	# Saving is the host's: in any other window it writes nothing.
	if not said("COULD_NOT_SAVE") and not bool(game.call("save")):
		say("COULD_NOT_SAVE")
	return chat_says("The host saved the game") and said("COULD_NOT_SAVE")

func second() -> bool:
	if role == "host":
		if not asked:
			asked = true
			if not bool(game.call("load")):
				say("LOAD_REFUSED")
		if not playing():
			return false
		var other := other_square()
		if other == null:
			return false
		var lobby := game.find_child("Lobby", true, false) as Control
		# The played seconds are the host's own field: a new game would read 0.
		if my_position().distance_to(HOST_PLACE) < 4.0 and other.position.distance_to(GUEST_PLACE) < 4.0 and not lobby.is_visible_in_tree() and int(game.call("played")) >= 2:
			say("LOADED_BOTH_IN_PLACE")
		if said("LOADED_BOTH_IN_PLACE") and other.position.distance_to(GUEST_GOES) < 6.0:
			say("GUEST_MOVES_AGAIN")
			return true
		return false
	if not playing():
		return false
	if not said("BACK_IN_PLACE"):
		if nodes_with_script("player.odin").size() == 2 and my_position().distance_to(GUEST_PLACE) < 4.0:
			say("BACK_IN_PLACE")
		return false
	return walk_to(GUEST_GOES)
