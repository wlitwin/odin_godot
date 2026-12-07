extends "res://howto_driver_base.gd"

# The guest walks into the lava. Its health falls on both windows, the host
# respawns it, and the guest's window puts its own square back on its spawn
# point. The host only watches.

const LAVA := Vector2(320, 180)
const GUEST_SPAWN := Vector2(480, 240)

func other_square() -> Node2D:
	for player in nodes_with_script("player.odin"):
		if (player as Node2D).position.distance_to(my_position()) > 1.0:
			return player as Node2D
	return null

func health_of(player: Node) -> int:
	return int((player.get_node("Health") as Label).text)

func step(_now_ms: int) -> bool:
	if not playing() or nodes_with_script("player.odin").size() < 2:
		return false
	if role == "guest":
		var hp := int(game.call("probe_player_hp", 0))
		if not said("HURT"):
			walk_to(LAVA)
			if hp < 100:
				say("HURT")
			return false
		if int(game.call("probe_player_deaths", 0)) == 1:
			stop()
			if my_position().distance_to(GUEST_SPAWN) < 2.0 and hp > 90:
				say("BACK_AT_SPAWN_WITH_HEALTH")
		return said("BACK_AT_SPAWN_WITH_HEALTH")
	var guest := other_square()
	if guest == null:
		return false
	if health_of(guest) < 100:
		say("SAW_GUEST_HURT")
	if said("SAW_GUEST_HURT") and guest.position.distance_to(GUEST_SPAWN) < 4.0 and health_of(guest) > 90:
		say("SAW_GUEST_BACK_AT_SPAWN")
	return said("SAW_GUEST_BACK_AT_SPAWN")
