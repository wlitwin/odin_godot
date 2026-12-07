extends "res://howto_driver_base.gd"

# The host walks to the coin and takes it. The coin is gone for three
# seconds, comes back, and the host takes it again. The guest only watches
# and must see the same counts.

const COIN := 320
var gone_at := -1
var asked_while_gone := false

func step(now_ms: int) -> bool:
	if not ready():
		return false
	if role == "guest":
		if probe("bag1") == 1 and probe("coin") == 0:
			say("SAW_COIN_GONE")
		if probe("bag1") == 2:
			say("SAW_SECOND_COIN_TAKEN")
		return said("SAW_COIN_GONE") and said("SAW_SECOND_COIN_TAKEN")
	if not walk_to(COIN):
		return false
	var bag := probe("bag1")
	if bag == 0:
		game.call("take")
		return false
	if bag == 1 and probe("coin") == 0:
		say("TOOK_THE_COIN")
		if gone_at < 0:
			gone_at = now_ms
		# One request while the coin is away: it must change nothing.
		if not asked_while_gone and now_ms - gone_at > 500:
			asked_while_gone = true
			game.call("take")
		return false
	if bag == 1:
		say("COIN_CAME_BACK after_ms=%d" % (now_ms - gone_at))
		game.call("take")
		return false
	say("TOOK_IT_AGAIN")
	return true
