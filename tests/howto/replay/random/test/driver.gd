extends "res://howto_driver_base.gd"

# The host stands on the coin and takes it three times. Each take is worth
# one, two or three, drawn by the World's generator. Both windows print the
# host's bag each time it changes; the act compares the two lists.

const COIN := 320
const TAKES := 3
var seen: Array[int] = []
var asked_at := -10000

func step(now_ms: int) -> bool:
	if not ready():
		return false
	var bag := probe("bag1")
	if bag > 0 and (seen.is_empty() or seen[-1] != bag):
		seen.append(bag)
		print(role.to_upper(), "_BAG ", bag)
	if seen.size() == TAKES:
		say("SAW_%d_TAKES" % TAKES)
		return true
	if role == "host" and walk_to(COIN) and now_ms - asked_at > 600:
		asked_at = now_ms
		game.call("take")
	return false
