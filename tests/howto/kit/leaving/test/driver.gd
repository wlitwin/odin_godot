extends "res://howto_driver_base.gd"

# The host keeps a square for two seconds after its player left. The first
# guest leaves: the host fades its square, then removes it. A second guest
# joins with the same token: it gets the same seat and a new square.

var leaving := OS.get_environment("LEAVE") == "1"
var left_at := -1

func squares() -> Array[Node]:
	return nodes_with_script("player.odin")

func faded() -> int:
	var count := 0
	for square in squares():
		if (square as Node2D).modulate.a < 0.5:
			count += 1
	return count

func configure() -> void:
	game.set("away_seconds", 2)

func step(now_ms: int) -> bool:
	if not playing():
		return false
	if role == "guest":
		if squares().size() == 2 and faded() == 0:
			say("TWO_SQUARES seat=%d" % int(game.call("probe_me")))
		if leaving and said("TWO_SQUARES seat=2"):
			if left_at < 0:
				left_at = now_ms
			elif now_ms - left_at > 1500:
				# End the process the way a closed window does.
				print("GUEST_LEAVING")
				quit(0)
			return false
		return not leaving and said("TWO_SQUARES seat=2")
	if squares().size() == 2 and faded() == 0:
		say("TWO_SQUARES_AGAIN" if said("SQUARE_REMOVED") else "TWO_SQUARES")
	if said("TWO_SQUARES") and squares().size() == 2 and faded() == 1:
		say("SQUARE_FADED")
	if said("SQUARE_FADED") and squares().size() == 1:
		say("SQUARE_REMOVED")
	return said("TWO_SQUARES_AGAIN")
