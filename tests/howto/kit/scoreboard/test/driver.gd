extends "res://howto_driver_base.gd"

# The guest stands on the hill and scores. Both windows hold the scoreboard
# key and read the guest's points from the stock scoreboard, which lists the
# columns player, ping and points and then one row per player.

const HILL := Vector2(320, 180)

func points_of(player_name: String) -> int:
	var cells := texts_in("Scoreboard")
	if cells.size() < 3 or cells[2] != "points":
		return -1
	var row := cells.find(player_name)
	return -1 if row < 0 or row + 2 >= cells.size() else int(cells[row + 2])

func step(now_ms: int) -> bool:
	if not playing() or nodes_with_script("player.odin").size() < 2:
		return false
	if role == "guest":
		walk_to(HILL)
	# Press the key again every second: the board is repainted when it opens.
	if now_ms % 1000 < 500:
		Input.action_press("scores")
	else:
		Input.action_release("scores")
	if points_of("Grace") >= 2 and points_of("Ada") == 0:
		say("BOARD_SHOWS_GUEST_POINTS")
	return said("BOARD_SHOWS_GUEST_POINTS")
