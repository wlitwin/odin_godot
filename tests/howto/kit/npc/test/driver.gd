extends "res://howto_driver_base.gd"

# The host's creature starts in the middle and walks toward the nearest
# square. Both windows see it leave the middle and arrive next to a square,
# and on the guest it never jumps more than a few pixels between frames.

const MIDDLE := Vector2(320, 180)
var last := Vector2.INF
var biggest_step := 0.0

func step(_now_ms: int) -> bool:
	var chasers := nodes_with_script("chaser.odin")
	if not playing() or chasers.is_empty():
		return false
	var at := (chasers[0] as Node2D).position
	if last != Vector2.INF:
		biggest_step = max(biggest_step, at.distance_to(last))
	last = at
	if at.distance_to(MIDDLE) > 40.0:
		say("CHASER_LEFT_THE_MIDDLE")
	for player in nodes_with_script("player.odin"):
		if at.distance_to((player as Node2D).position) < 20.0:
			say("CHASER_REACHED_A_SQUARE")
	if said("CHASER_REACHED_A_SQUARE") and not said("SMOOTH") and not said("JUMPY"):
		say("SMOOTH" if biggest_step < 12.0 else "JUMPY step=%0.1f" % biggest_step)
	return said("CHASER_REACHED_A_SQUARE")
