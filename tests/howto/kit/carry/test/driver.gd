extends "res://howto_driver_base.gd"

# The host walks to the ball and carries it to the left. The guest then walks
# into the ball, takes it and carries it to the right. Each window sees the
# ball ride above whichever square holds it.

const ABOVE := Vector2(0, -14)

func ball() -> Node2D:
	var found := nodes_with_script("ball.odin")
	return null if found.is_empty() else found[0] as Node2D

func other_square() -> Node2D:
	for player in nodes_with_script("player.odin"):
		if (player as Node2D).position.distance_to(my_position()) > 1.0:
			return player as Node2D
	return null

func rides_me() -> bool:
	return ball().position.distance_to(my_position() + ABOVE) < 3.0

func rides_other() -> bool:
	return other_square() != null and ball().position.distance_to(other_square().position + ABOVE) < 8.0

func step(_now_ms: int) -> bool:
	if not playing() or ball() == null:
		return false
	if role == "host":
		if not said("BALL_RIDES_ME"):
			if rides_me():
				say("BALL_RIDES_ME")
			else:
				walk_to(ball().position)
			return false
		# Carry it away from the middle, then stand still so the guest can come for it.
		if not said("CARRIED_IT"):
			if walk_to(Vector2(200, 200)) and rides_me():
				say("CARRIED_IT")
			return false
		if rides_other() and other_square().position.x > 400.0:
			say("BALL_RIDES_GUEST")
		return said("BALL_RIDES_GUEST")
	if not said("BALL_RIDES_HOST"):
		if rides_other() and other_square().position.distance_to(Vector2(200, 200)) < 6.0:
			say("BALL_RIDES_HOST")
		return false
	if not said("BALL_RIDES_ME"):
		if rides_me():
			say("BALL_RIDES_ME")
		else:
			walk_to(ball().position)
		return false
	if walk_to(Vector2(480, 240)) and rides_me():
		say("CARRIED_IT")
	return said("CARRIED_IT")
