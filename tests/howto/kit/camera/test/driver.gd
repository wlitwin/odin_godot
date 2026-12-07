extends "res://howto_driver_base.gd"

# Each window's camera sits on that window's own square and follows it when
# it walks.

var walked := false

func step(_now_ms: int) -> bool:
	if not playing() or nodes_with_script("player.odin").size() < 2:
		return false
	var camera := game.get_node("Camera") as Camera2D
	var target := Vector2(300, 200)
	if not walked:
		walked = walk_to(target)
		return false
	if camera.position.distance_to(my_position()) < 1.0 and my_position().distance_to(target) < 4.0:
		say("CAMERA_ON_MY_SQUARE")
	return said("CAMERA_ON_MY_SQUARE")
