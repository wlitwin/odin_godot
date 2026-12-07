extends "res://howto_driver_base.gd"

# Two runs of the game. PART says which one this window belongs to.
#   first   host and guest walk to their places, the host saves, and both
#           windows close.
#   second  a new host window loads the file from its lobby: both squares
#           stand where they stood and the lobby is hidden, as in any running
#           game. The guest joins with the token it had,
#           finds its square where it left it, and moves it.

const HOST_PLACE := Vector2(500, 300)
const GUEST_PLACE := Vector2(120, 300)
const GUEST_GOES := Vector2(200, 240)
var part := OS.get_environment("PART")
var asked := false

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

func step(_now_ms: int) -> bool:
	return first() if part == "first" else second()

func first() -> bool:
	if not playing():
		return false
	if role == "host":
		if not walk_to(HOST_PLACE):
			return false
		var other := other_square()
		if other == null or other.position.distance_to(GUEST_PLACE) > 4.0:
			return false
		if not said("SAVED") and not said("SAVE_REFUSED"):
			say("SAVED" if bool(game.call("save")) else "SAVE_REFUSED")
		return said("SAVED")
	if not walk_to(GUEST_PLACE):
		return false
	return chat_says("The host saved the game")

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
		if my_position().distance_to(HOST_PLACE) < 4.0 and other.position.distance_to(GUEST_PLACE) < 4.0 and not lobby.is_visible_in_tree():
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
