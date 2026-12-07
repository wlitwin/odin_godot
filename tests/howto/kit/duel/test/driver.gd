extends "res://howto_driver_base.gd"

# The guest steps away from its spawn point. The host walks level with it and
# fires until the guest's health is used up. The guest's square is then back
# on its spawn point with full health in both windows, and both scoreboards
# show one kill for the host.

const HOST_STAND := Vector2(200, 240)
const GUEST_SPAWN := Vector2(480, 240)
const GUEST_STAND := Vector2(440, 240)
var fired_at := -10000
var lowest := 100

func health_near(place: Vector2) -> int:
	for player in nodes_with_script("player.odin"):
		if (player as Node2D).position.distance_to(place) < 4.0:
			return int((player.get_node("Health") as Label).text)
	return -1

func kills_of(player_name: String) -> int:
	var cells := texts_in("Scoreboard")
	var column := cells.find("kills")
	var row := cells.find(player_name)
	return -1 if column < 0 or row < 0 or row + column >= cells.size() else int(cells[row + column])

func step(now_ms: int) -> bool:
	if not playing() or nodes_with_script("player.odin").size() < 2:
		return false
	if now_ms % 1000 < 500:
		Input.action_press("scores")
	else:
		Input.action_release("scores")
	if kills_of("Ada") == 1 and kills_of("Grace") <= 0:
		say("BOARD_SHOWS_ONE_KILL")
	if role == "guest":
		var mine := int(game.call("probe_player_hp", 0))
		lowest = min(lowest, mine)
		if not said("STEPPED_AWAY"):
			if walk_to(GUEST_STAND):
				say("STEPPED_AWAY")
			return false
		if lowest <= 25 and mine == 100 and my_position().distance_to(GUEST_SPAWN) < 2.0:
			say("RESPAWNED_AT_SPAWN_POINT")
		return said("RESPAWNED_AT_SPAWN_POINT") and said("BOARD_SHOWS_ONE_KILL")
	if not said("IN_PLACE"):
		if walk_to(HOST_STAND):
			say("IN_PLACE")
		return false
	var at_stand := health_near(GUEST_STAND)
	if at_stand > 0 and at_stand < 100:
		say("SAW_GUEST_HURT")
	if said("SAW_GUEST_HURT") and health_near(GUEST_SPAWN) == 100:
		say("SAW_GUEST_RESPAWN")
	if not said("SAW_GUEST_RESPAWN") and now_ms - fired_at > 500:
		fired_at = now_ms
		tap("move_right")
		tap("fire")
	return said("SAW_GUEST_RESPAWN") and said("BOARD_SHOWS_ONE_KILL")
