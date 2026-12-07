extends "res://howto_driver_base.gd"

# The two players start facing each other. The host fires: the bullet flies
# to the guest and the guest's hit count goes up in both windows. The guest
# fires back. Then the host asks twice within the reload time: only one
# bullet flies, so the guest's count goes up by one more, not two.

var fired := 0
var fired_at := -10000

# The two hit counts on the status line.
func hit_counts() -> Array[int]:
	var found := RegEx.create_from_string("hit (\\d+) / (\\d+)").search(status())
	if found == null:
		return [-1, -1]
	return [int(found.get_string(1)), int(found.get_string(2))]

func bullets_flying() -> int:
	var count := 0
	for node in game.get_children():
		if node is Polygon2D and node.name.begins_with("@") and (node as Polygon2D).visible:
			count += 1
	return count

func step(now_ms: int) -> bool:
	if not ready() or probe("seat") < 1:
		return false
	var counts := hit_counts()
	if bullets_flying() > 0:
		say("SAW_A_BULLET")
	if role == "guest":
		# Fire back once, after being hit.
		if counts[1] >= 1 and fired == 0:
			fired = 1
			game.call("fire")
		return counts == [1, 2] and said("SAW_A_BULLET")
	# Wait for the guest: a bullet only hits a player who is connected.
	if counts == [0, 0] and fired == 0 and (game.get_node("Player2") as Node2D).visible:
		fired = 1
		fired_at = now_ms
		game.call("fire")
	if counts == [1, 1] and fired == 1:
		# Two requests in two frames: the second is inside the reload time.
		fired = 3
		fired_at = now_ms
		game.call("fire")
		game.call("fire")
	if fired == 3 and now_ms - fired_at > 2500:
		say("COUNTS_%d_%d" % [counts[0], counts[1]])
		return counts == [1, 2] and said("SAW_A_BULLET")
	return false
