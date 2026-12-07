extends "res://howto_driver_base.gd"

# Both squares walk to the ball and press the key on the same frame of the
# act: exactly one of them gets it. The other then takes it away, carries it
# off, and puts it down, where it stays. Both scoreboards show points for
# both players.

const ABOVE := Vector2(0, -14)
const MIDDLE := Vector2(320, 180)
# A ball that is put down rests at the last position the host received from
# its carrier. The carrier moves up to 8 pixels in one network tick, so that
# is how far the resting place can be from where the carrier stood. Both
# windows print where the ball rests (RESTS x y), and the act compares them:
# the host sends that position with the release, so they agree.
const RESTS_WITHIN := 12.0
var asked_at := -10000
var free_since := -1

func ball() -> Node2D:
	var found := nodes_with_script("ball.odin")
	return null if found.is_empty() else found[0] as Node2D

func other_square() -> Node2D:
	for player in nodes_with_script("player.odin"):
		if (player as Node2D).position.distance_to(my_position()) > 1.0:
			return player as Node2D
	return null

# The example tints the ball with its holder's color and leaves a free ball white.
func ball_free() -> bool:
	var color := (ball().get_node("Skin") as Polygon2D).color
	return color.r > 0.95 and color.g > 0.95 and color.b > 0.95

func rides_me() -> bool:
	return not ball_free() and ball().position.distance_to(my_position() + ABOVE) < 3.0

func rides_other() -> bool:
	return not ball_free() and other_square() != null and ball().position.distance_to(other_square().position + ABOVE) < 8.0

func points_of(player_name: String) -> int:
	var cells := texts_in("Scoreboard")
	var column := cells.find("points")
	var row := cells.find(player_name)
	return -1 if column < 0 or row < 0 or row + column >= cells.size() else int(cells[row + column])

# Once the ball has been free for half a second, print where it rests.
func report_rest(now_ms: int) -> void:
	if not ball_free():
		free_since = -1
		return
	if free_since < 0:
		free_since = now_ms
	elif now_ms - free_since > 500 and not said("RESTED"):
		say("RESTED")
		print(role.to_upper(), "_RESTS %.1f %.1f" % [ball().position.x, ball().position.y])

func ask(now_ms: int) -> void:
	if now_ms - asked_at > 700:
		asked_at = now_ms
		tap("use")

func step(now_ms: int) -> bool:
	if not playing() or ball() == null or other_square() == null:
		return false
	if now_ms % 1000 < 500:
		Input.action_press("scores")
	else:
		Input.action_release("scores")
	if points_of("Ada") > 0 and points_of("Grace") > 0:
		say("BOTH_HAVE_POINTS")
	# Stand on opposite sides of the ball, a few pixels from it.
	var side := Vector2(-18, 0) if role == "host" else Vector2(18, 0)
	if not said("AT_THE_BALL"):
		if walk_to(MIDDLE + side):
			say("AT_THE_BALL")
		return false
	if not said("HELD_BY_SOMEONE"):
		# Both ask as soon as both stand at the ball.
		if other_square().position.distance_to(MIDDLE - side) < 4.0:
			ask(now_ms)
		if rides_me():
			say("HELD_BY_SOMEONE first=me")
			say("HELD_BY_SOMEONE")
		elif rides_other():
			say("HELD_BY_SOMEONE first=other")
			say("HELD_BY_SOMEONE")
		return false
	if said("HELD_BY_SOMEONE first=other"):
		# Take it away, carry it to a corner, put it down, step aside.
		if not said("TOOK_IT"):
			if rides_me():
				say("TOOK_IT")
			elif walk_to(ball().position - ABOVE, 16.0):
				# Close enough to the holder to reach the ball.
				ask(now_ms)
			return false
		var corner := Vector2(120, 300) if role == "host" else Vector2(520, 300)
		if not said("PUT_IT_DOWN"):
			if walk_to(corner):
				if not ball_free():
					ask(now_ms)
				elif ball().position.distance_to(corner + ABOVE) < RESTS_WITHIN:
					say("PUT_IT_DOWN")
			return false
		if said("PUT_IT_DOWN"):
			report_rest(now_ms)
		if walk_to(corner + Vector2(0, -80)) and ball_free() and ball().position.distance_to(corner + ABOVE) < RESTS_WITHIN:
			say("BALL_STAYED")
		return said("BALL_STAYED") and said("RESTED") and said("BOTH_HAVE_POINTS")
	# The first holder stands still and watches the ball leave and come to rest.
	if rides_other():
		say("LOST_IT")
	if said("LOST_IT") and ball_free() and ball().position.y > 250.0:
		say("SAW_IT_PUT_DOWN")
	if said("SAW_IT_PUT_DOWN"):
		report_rest(now_ms)
	return said("SAW_IT_PUT_DOWN") and said("RESTED") and said("BOTH_HAVE_POINTS")
