extends "res://howto_driver_base.gd"

# Rounds of two seconds with a three-second pause. Each window shows the
# clock, cannot move its square during the pause, and can move it again in
# the next round. The guest arrives during the first pause.

var stood_at := Vector2.INF
var stood_since := -1

func configure() -> void:
	game.set("round_seconds", 2)

func clock() -> String:
	var found := nodes_with_script("match.odin")
	return "" if found.is_empty() else (found[0] as Label).text

func step(now_ms: int) -> bool:
	if not playing():
		return false
	var text := clock()
	if text.begins_with("Round"):
		say("CLOCK_SHOWN")
	if not said("CLOCK_SHOWN"):
		return false
	Input.action_press("move_right")
	if text.ends_with("is over"):
		say("ROUND_OVER")
		if said("MOVED_AGAIN"):
			return true
		if stood_since < 0:
			stood_since = now_ms
			stood_at = my_position()
		elif now_ms - stood_since > 500 and my_position() == stood_at:
			say("STOOD_STILL")
		return false
	if said("STOOD_STILL") and my_position().x > stood_at.x + 4.0:
		say("MOVED_AGAIN")
	return said("MOVED_AGAIN")
