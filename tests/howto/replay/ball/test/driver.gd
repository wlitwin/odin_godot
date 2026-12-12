extends "res://howto_driver_base.gd"

# The host walks right into the ball and stops. The ball flies to the right
# wall, comes back off it, rolls through the players and comes to rest. Both
# windows report what they drew: that the ball flew right, came back, and
# where it rests. The guest only watches.

const START := 520.0
var last_x := START
var rightmost := START
var still_since := -1

func ball_x() -> float:
	var ball := game.get_node_or_null("Ball") as Node2D
	return ball.position.x if ball != null else -1.0

func step(now_ms: int) -> bool:
	if not ready() or ball_x() < 0:
		return false
	var x := ball_x()
	if not said("KICKED"):
		if absf(x - START) > 0.01:
			say("KICKED")
		elif role == "host":
			# Walk right until the ball moves, then stand still.
			game.call("move", 1)
			return false
		else:
			say("BALL_AT_START")
			return false
	game.call("move", 0)
	rightmost = maxf(rightmost, x)
	if x < rightmost - 40.0:
		say("CAME_BACK_OFF_THE_WALL rightmost=%d" % int(round(rightmost)))
	if absf(x - last_x) > 0.001:
		still_since = now_ms
	last_x = x
	if said("CAME_BACK_OFF_THE_WALL rightmost=%d" % int(round(rightmost))) and now_ms - still_since > 700:
		say("RESTS_AT %.2f" % x)
		return true
	return false
