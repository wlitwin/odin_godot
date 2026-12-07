extends "res://howto_driver_base.gd"

# The host takes the coin, asks to give it while the guest is far away (the
# request is refused: the bags do not change), walks to the guest and gives
# it. Both windows end with the coin in the guest's bag.

const COIN := 320
const GUEST_AT := 420
var asked_far_at := -1

func step(now_ms: int) -> bool:
	if not ready():
		return false
	var mine := probe("bag1")
	var theirs := probe("bag2")
	if role == "guest":
		if mine == 1 and theirs == 0:
			say("HOST_HAS_THE_COIN")
		if said("HOST_HAS_THE_COIN") and mine == 0 and theirs == 1:
			say("GOT_THE_COIN")
		return said("GOT_THE_COIN")
	if not said("TOOK_THE_COIN"):
		if walk_to(COIN):
			game.call("take")
		if mine == 1:
			say("TOOK_THE_COIN")
		return false
	if not said("FAR_GIVE_REFUSED"):
		# 100 away from the guest: out of reach.
		if asked_far_at < 0:
			asked_far_at = now_ms
			game.call("give")
		elif now_ms - asked_far_at > 800 and mine == 1 and theirs == 0:
			say("FAR_GIVE_REFUSED")
		return false
	if mine == 1:
		if walk_to(GUEST_AT - 12):
			game.call("give")
		return false
	if theirs == 1:
		say("GAVE_THE_COIN")
	return said("GAVE_THE_COIN")
