extends "res://howto_driver_base.gd"

# The guest waves once a second. The particles on the guest's square start on
# both windows. The host never waves, so its own square's particles stay off.

const GUEST_SPAWN := Vector2(480, 240)
var waved_at := -1000

func bursting_at(place: Vector2) -> bool:
	for player in nodes_with_script("player.odin"):
		if (player as Node2D).position.distance_to(place) < 2.0:
			return (player.get_node("Burst") as CPUParticles2D).emitting
	return false

func step(now_ms: int) -> bool:
	if not playing() or nodes_with_script("player.odin").size() < 2:
		return false
	if role == "guest" and now_ms - waved_at > 1000 and not said("SAW_WAVE"):
		waved_at = now_ms
		tap("wave")
	if bursting_at(GUEST_SPAWN):
		say("SAW_WAVE")
	if bursting_at(Vector2(160, 120)):
		say("HOST_SQUARE_WAVED_FAIL")
	# Stay a moment after the first wave so the other window sees one too.
	return said("SAW_WAVE") and now_ms - waved_at > 800
