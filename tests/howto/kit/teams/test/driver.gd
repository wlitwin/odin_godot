extends "res://howto_driver_base.gd"

# Two players: each window shows one red square on the left side and one blue
# square on the right side, and this window's own square is where its probe
# says it is.

func step(_now_ms: int) -> bool:
	var squares := nodes_with_script("player.odin")
	if not playing() or squares.size() < 2:
		return false
	var red_left := 0
	var blue_right := 0
	for square in squares:
		var color := (square.get_node("Skin") as Polygon2D).color
		var x := (square as Node2D).position.x
		if color.r > 0.8 and color.b < 0.4 and x < 200.0:
			red_left += 1
		if color.b > 0.8 and color.r < 0.4 and x > 440.0:
			blue_right += 1
	if red_left == 1 and blue_right == 1:
		say("ONE_RED_LEFT_ONE_BLUE_RIGHT team=%d" % int(game.call("probe_player_team", 0)))
	return _said.size() > 1
