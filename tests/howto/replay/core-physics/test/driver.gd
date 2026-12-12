extends "res://howto_driver_base.gd"

# The host rolls its ball into the crate. The guest then jumps, asks for a
# second jump while in the air, rolls off the floor and waits to be put back.
# Each window reports what it drew of this. When nothing has been pressed for
# a while, each prints where it drew the three bodies at a few ticks; the act
# compares those lines between the two windows.

const START := Vector3(3, 0.35, 0)
var quiet_since := -1
var printed := 0

func stop() -> void:
	game.call("move", 0, 0)

func at(body: String) -> Vector3:
	return (game.get_node("World/" + body) as Node3D).position

func place(v: Vector3) -> String:
	return "%.3f,%.3f,%.3f" % [v.x, v.y, v.z]

func step(now_ms: int) -> bool:
	if not ready():
		return false
	var crate := at("Crate")
	var ball := at("Ball2")

	if crate.x > 1.0:
		say("CRATE_MOVED")
	if said("CRATE_MOVED") and ball.y > 0.8:
		say("BALL2_JUMPED")
	if said("BALL2_JUMPED") and ball.y < -1.0:
		say("BALL2_FELL")
	if said("BALL2_FELL") and ball.distance_to(START) < 0.2:
		say("BALL2_CAME_BACK")

	if role == "host":
		game.call("move", 0 if said("CRATE_MOVED") else 1, 0)
	elif not said("CRATE_MOVED"):
		pass
	elif not said("BALL2_JUMPED"):
		if not said("ASKED"):
			say("ASKED")
			game.call("jump")
	elif not said("ASKED_IN_THE_AIR"):
		say("ASKED_IN_THE_AIR")
		game.call("jump")
	elif not said("BALL2_FELL"):
		# Back on the floor: roll to the right edge and over it.
		game.call("move", 1 if ball.y < 0.4 else 0, 0)
	else:
		game.call("move", 0, 0)

	if not said("BALL2_CAME_BACK"):
		return false
	if quiet_since < 0:
		quiet_since = now_ms
	if now_ms - quiet_since < 600:
		return false
	var tick := probe("tick")
	if tick % 10 == 0 and not said("AT %d" % tick) and printed < 6:
		printed += 1
		_said["AT %d" % tick] = true
		print("%s_AT %d crate=%s ball1=%s ball2=%s" % [role.to_upper(), tick, place(crate), place(at("Ball1")), place(ball)])
	if printed < 6:
		return false
	say("JUMPS2 %d" % probe("jumps2"))
	return true
