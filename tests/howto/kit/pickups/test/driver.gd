extends "res://howto_driver_base.gd"

# Each window sees the coins the host put down, walks its square onto the
# nearest one, and then sees its own count and the other square's count rise.

func coins_shown() -> int:
	return nodes_with_script("coin.odin").size()

func nearest_coin() -> Vector2:
	var best := Vector2.INF
	for coin in nodes_with_script("coin.odin"):
		if best == Vector2.INF or my_position().distance_to(coin.position) < my_position().distance_to(best):
			best = coin.position
	return best

func counts_shown() -> Array[String]:
	var texts: Array[String] = []
	for player in nodes_with_script("player.odin"):
		texts.append((player.get_node("Count") as Label).text)
	return texts

func step(_now_ms: int) -> bool:
	if not playing():
		return false
	if coins_shown() == 3:
		say("THREE_COINS")
	if not said("THREE_COINS"):
		return false
	# The guest arrives after the host's square has a coin (act.sh), so the
	# first thing it must show is a count that came with the square's spawn.
	if role == "guest" and not said("SAW_COUNT_AT_SPAWN"):
		if counts_shown().size() == 2 and counts_shown().has("1"):
			say("SAW_COUNT_AT_SPAWN")
		return false
	if int(game.call("probe_player_coins", 0)) == 0:
		var coin := nearest_coin()
		if coin != Vector2.INF:
			walk_to(coin)
		return false
	stop()
	say("TOOK_A_COIN")
	# Done once both squares show a count above zero and the floor has three coins again.
	var texts := counts_shown()
	if texts.size() == 2 and not texts.has("0"):
		say("BOTH_COUNTS_SHOWN")
	return said("BOTH_COUNTS_SHOWN") and coins_shown() == 3
