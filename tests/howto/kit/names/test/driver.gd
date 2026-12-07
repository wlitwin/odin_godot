extends "res://howto_driver_base.gd"

# Each window shows "Ada" over the host's square and "Grace" over the guest's.

const HOST_SPAWN := Vector2(160, 120)
const GUEST_SPAWN := Vector2(480, 240)

func tag_at(place: Vector2) -> String:
	for player in nodes_with_script("player.odin"):
		if (player as Node2D).position.distance_to(place) < 2.0:
			return (player.get_node("Tag") as Label).text
	return ""

func step(_now_ms: int) -> bool:
	if not playing():
		return false
	if tag_at(HOST_SPAWN) == "Ada" and tag_at(GUEST_SPAWN) == "Grace":
		say("BOTH_NAMES_SHOWN")
	return said("BOTH_NAMES_SHOWN")
