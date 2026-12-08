extends "res://howto_driver_base.gd"

# The simulation core: the server moves every square. The host's square walks
# up and down. The guest stands to its left, faces right, and holds the fire
# key for a moment each time the host's square, as the guest's window draws
# it, crosses the guest's line. Both windows are behind 120 ms of latency, so
# by the time a shot reaches the server that square has walked on by several
# times its own size. The server must still count the hits.

const TOP := Vector2(420, 90)
const BOTTOM := Vector2(420, 270)
const STAND := Vector2(200, 180)
const SHOTS := 5
var down := true
var faced := false
var shots := 0
var last_shot := -10000
var inside := false
var enough_at := -1
var fire_until := -1

func other_square() -> Node2D:
	for player in nodes_with_script("player.odin"):
		if (player as Node2D).position.distance_to(my_position()) > 1.0:
			return player as Node2D
	return null

func hits_shown(square: Node2D) -> int:
	return int((square.get_node("Hits") as Label).text)

func me() -> Node2D:
	for player in nodes_with_script("player.odin"):
		if (player as Node2D).position.distance_to(my_position()) <= 1.0:
			return player as Node2D
	return null

func step(now_ms: int) -> bool:
	if fire_until >= 0 and now_ms >= fire_until:
		Input.action_release("fire")
		fire_until = -1
	if not playing() or other_square() == null or me() == null:
		return false
	if role == "host":
		# Walk up and down for as long as the guest is shooting.
		if walk_to(BOTTOM if down else TOP):
			down = not down
		if hits_shown(me()) >= SHOTS - 1:
			say("HIT_%d_TIMES" % (SHOTS - 1))
			if enough_at < 0:
				enough_at = now_ms
		# Keep walking a little longer: the guest may have a shot left.
		return enough_at >= 0 and now_ms - enough_at > 4000
	# Come to the standing place from the left, so the square faces right.
	if not faced:
		if not said("LEFT_OF_PLACE"):
			if walk_to(STAND - Vector2(40, 0)):
				say("LEFT_OF_PLACE")
			return false
		# Straight to the right and nothing else, so the square faces right.
		# Correcting the height on the way could end the walk on a diagonal.
		stop()
		if my_position().x < STAND.x:
			Input.action_press("move_right")
			return false
		faced = true
		say("FACING_RIGHT")
	var target := other_square()
	var on_line: bool = abs(target.position.y - my_position().y) <= 2.0
	# One shot per crossing, and only while there are shots left.
	if on_line and not inside and shots < SHOTS and now_ms - last_shot > 700:
		# Held for a tenth of a second: the lane samples the key once per tick,
		# and the reload time lets one shot leave.
		Input.action_press("fire")
		fire_until = now_ms + 100
		shots += 1
		last_shot = now_ms
		print("GUEST_SHOT %d target_y=%.1f" % [shots, target.position.y])
	inside = on_line
	if shots == SHOTS and now_ms - last_shot > 1500:
		print("GUEST_HITS %d of %d" % [hits_shown(target), SHOTS])
		say("COUNTED")
		return true
	return false
