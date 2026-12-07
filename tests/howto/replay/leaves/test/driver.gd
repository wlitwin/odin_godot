extends "res://howto_driver_base.gd"

# The guest walks to the coin, takes it, and closes its window. The host sees
# the coin in the guest's bag, and then back on the board once the guest is
# gone; the host can then take it, and stays until the file DONE_FILE appears.
# The late window joins after the guest left: the host refuses it, and its
# status line says why.

const COIN := 320
var took_at := -1

func step(now_ms: int) -> bool:
	if role == "late":
		if status() == "The game is full.":
			say("TOLD_THE_GAME_IS_FULL")
			return true
		return false
	if not ready():
		return false
	if role == "guest":
		if probe("bag2") == 0:
			if walk_to(COIN):
				game.call("take")
			return false
		game.call("move", 0)
		if took_at < 0:
			took_at = now_ms
		elif now_ms - took_at > 1000:
			# End the process the way a closed window does.
			print("GUEST_LEAVING")
			quit(0)
		return false
	if probe("bag2") == 1 and probe("coin") == 0:
		say("GUEST_HAS_THE_COIN")
	if said("GUEST_HAS_THE_COIN") and probe("bag2") == 0 and probe("coin") == 1:
		say("COIN_BACK_ON_THE_BOARD")
	if not said("COIN_BACK_ON_THE_BOARD"):
		return false
	if probe("bag1") == 0:
		if walk_to(COIN):
			game.call("take")
		return false
	say("TOOK_IT_MYSELF")
	return FileAccess.file_exists(OS.get_environment("DONE_FILE"))
