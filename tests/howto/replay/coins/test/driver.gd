extends "res://howto_driver_base.gd"

# The host takes the coin, gives it to the guest, then takes the returning
# coin three times and wins. Both windows end with the same bags, the same
# winner, and a status line that says who won; a request after the win
# changes nothing.

const COIN := 320
const GUEST_AT := 420
var asked_after_win_at := -1

func step(now_ms: int) -> bool:
	if not ready():
		return false
	var mine := probe("bag1")
	var theirs := probe("bag2")
	var winner := probe("winner")
	if winner == 1 and status().contains("player 1 wins"):
		say("STATUS_SAYS_PLAYER_1_WINS bags=%d/%d" % [mine, theirs])
	if role == "guest":
		if theirs == 1:
			say("WAS_GIVEN_A_COIN")
		return said("WAS_GIVEN_A_COIN") and winner == 1 and _said.keys().any(func(key): return str(key).begins_with("STATUS_SAYS"))
	# The host: one coin to give away first.
	if not said("GAVE_ONE"):
		if mine == 0 and theirs == 0:
			if walk_to(COIN) and probe("coin") == 1:
				game.call("take")
		elif mine == 1 and theirs == 0:
			if walk_to(GUEST_AT - 12):
				game.call("give")
		elif theirs == 1:
			say("GAVE_ONE")
		return false
	if winner == 0:
		if walk_to(COIN) and probe("coin") == 1:
			game.call("take")
		return false
	# Won. One more request must be refused: the coin on the board stays.
	if asked_after_win_at < 0:
		if probe("coin") == 1:
			asked_after_win_at = now_ms
			game.call("take")
		return false
	if now_ms - asked_after_win_at > 800 and probe("coin") == 1 and probe("bag1") == 3:
		say("NO_TAKING_AFTER_THE_WIN")
	return said("NO_TAKING_AFTER_THE_WIN") and _said.keys().any(func(key): return str(key).begins_with("STATUS_SAYS"))
