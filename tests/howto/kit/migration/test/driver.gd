extends "res://howto_driver_base.gd"

# Three players. After twelve seconds the act kills the host. One of the two
# guests becomes the host and carries on counting the seconds from the old
# host's count; the other is told it is rejoining, rejoins, and sees the new
# host's square walk.
#
# When the test ends and the new host's window closes, the remaining guest
# takes over in turn. That is the same feature working again, so a window
# that was told it is rejoining is never counted as the first successor.

var first_seen := {} # where each other square was when this window was back in

func _initialize() -> void:
	super._initialize()
	timeout_ms = 70000

func connected_count() -> int:
	var count := 0
	for row in game.call("roster"):
		if row.connected:
			count += 1
	return count

func hint() -> String:
	return (game.get_node("Hint") as Label).text

# The number in "Hosting for N s", or -1 when the hint says something else.
func hosting_seconds() -> int:
	if not hint().begins_with("Hosting for "):
		return -1
	return int(hint().trim_prefix("Hosting for ").trim_suffix(" s"))

func step(now_ms: int) -> bool:
	if not playing():
		return false
	if nodes_with_script("player.odin").size() == 3:
		say("THREE_SQUARES")
	if role == "host":
		# The host sends a copy of the game to a guest every five seconds. By
		# twelve seconds a copy with a count of at least five has gone out.
		if hosting_seconds() >= 12:
			say("TWELVE_SECONDS")
		return false
	if not said("THREE_SQUARES"):
		return false
	if hint() == "The host left. Rejoining...":
		say("TOLD_IT_IS_REJOINING")
	if hint().begins_with("Hosting for ") and not said("TOLD_IT_IS_REJOINING"):
		# The successor: its count carries on from the old host's. Only the
		# first reading counts: a count that started again from zero would
		# also pass five a few seconds later.
		if not said("TOOK_OVER"):
			say("TOOK_OVER")
			print(role.to_upper(), "_FIRST_COUNT ", hosting_seconds())
			if hosting_seconds() >= 5:
				say("COUNT_CARRIED_ON")
		if connected_count() == 2:
			say("OTHER_GUEST_REJOINED")
		# Walk left and right so the rejoined guest has movement to see.
		walk_to(Vector2(200.0 if (now_ms / 1500) % 2 == 0 else 440.0, my_position().y))
		return said("OTHER_GUEST_REJOINED") and FileAccess.file_exists(OS.get_environment("DONE_FILE"))
	if said("TOLD_IT_IS_REJOINING") and connected_count() == 2 and not hint().begins_with("Hosting"):
		# Back in: one of the other squares, the new host's, must be walking
		# on this window. The old host's square stands still.
		for player in nodes_with_script("player.odin"):
			var at := (player as Node2D).position
			if at.distance_to(my_position()) < 1.0:
				continue
			var id := player.get_instance_id()
			if not first_seen.has(id):
				first_seen[id] = at
			elif abs(at.x - first_seen[id].x) > 30.0:
				say("SEES_THE_NEW_HOST_MOVE")
	return said("SEES_THE_NEW_HOST_MOVE")
