extends "res://howto_driver_base.gd"

# Each window first asks from too far away and is refused, then walks to the
# lamp and switches it. The guest arrives after the host has lit the lamp, so
# it must show the lamp lit from the start, and then switches it off.

var asked_at := -1000

func lamp() -> Node2D:
	var lamps := nodes_with_script("lamp.odin")
	return null if lamps.is_empty() else lamps[0] as Node2D

func lit() -> bool:
	return (lamp().get_node("Skin") as Polygon2D).color.r > 0.9

func hint() -> String:
	return (game.get_node("Hint") as Label).text

# Tap `use`, at most twice a second.
func ask(now_ms: int) -> void:
	if now_ms - asked_at > 500:
		asked_at = now_ms
		tap("use")

func step(now_ms: int) -> bool:
	if not playing() or lamp() == null:
		return false
	if role == "guest" and not said("SAW_LIT_AT_SPAWN"):
		if lit():
			say("SAW_LIT_AT_SPAWN")
		return false
	if not said("REFUSED_FAR"):
		ask(now_ms)
		if hint() == "Too far from the lamp":
			say("REFUSED_FAR")
		return false
	if role == "host":
		if not said("LIT"):
			if walk_to(lamp().position, 20.0):
				ask(now_ms)
			if lit():
				say("LIT")
			return false
		# The guest switches it off again.
		if not lit():
			say("DARK_AGAIN")
		return said("DARK_AGAIN")
	if walk_to(lamp().position, 20.0):
		ask(now_ms)
	if not lit() and hint() == "":
		say("DARK_AGAIN")
	return said("DARK_AGAIN")
