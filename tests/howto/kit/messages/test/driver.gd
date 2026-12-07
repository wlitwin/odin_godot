extends "res://howto_driver_base.gd"

# Three players: Ada hosts, Grace and Lin join. Grace stands next to Lin and
# nudges: only Lin's window says so, with Grace's name. Then the host walks to
# Grace and nudges her: only Grace's window says so.

var part := OS.get_environment("PART")
var nudged_at := -10000

func hint() -> String:
	return (game.get_node("Hint") as Label).text

func square_named_at(place: Vector2) -> bool:
	for player in nodes_with_script("player.odin"):
		if (player as Node2D).position.distance_to(place) < 3.0:
			return true
	return false

func step(now_ms: int) -> bool:
	if not playing() or nodes_with_script("player.odin").size() < 3:
		return false
	say("THREE_SQUARES")
	if hint() != "":
		say("HINT: " + hint())
	if part == "grace":
		# Lin is the third player and starts at the third spawn point.
		if not said("HINT: Ada nudged you"):
			if walk_to(Vector2(480, 150)) and now_ms - nudged_at > 1000 and not FileAccess.file_exists(OS.get_environment("LIN_FILE")):
				nudged_at = now_ms
				tap("nudge")
			return false
		return true
	if part == "lin":
		if said("HINT: Grace nudged you"):
			if not FileAccess.file_exists(OS.get_environment("LIN_FILE")):
				FileAccess.open(OS.get_environment("LIN_FILE"), FileAccess.WRITE).close()
		return FileAccess.file_exists(OS.get_environment("DONE_FILE"))
	# The host: once Lin has been nudged, walk next to Grace and nudge her.
	if not FileAccess.file_exists(OS.get_environment("LIN_FILE")):
		return false
	if walk_to(Vector2(470, 170)) and now_ms - nudged_at > 1000:
		nudged_at = now_ms
		tap("nudge")
	return FileAccess.file_exists(OS.get_environment("DONE_FILE"))
