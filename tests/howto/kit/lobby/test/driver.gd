extends "res://howto_driver_base.gd"

# Host and guest sit in the lobby. The host presses Start while nobody is
# ready, then while only it is ready: nothing happens. The guest says it is
# ready three seconds in; the host's next Start begins the game with two
# squares in both windows.

const LOBBY := 2 # kboot.Boot_Phase.Lobby
var lobby_since := -1
var tapped := false
var pressed_at := -10000

func step(now_ms: int) -> bool:
	var phase := int(game.call("probe_phase"))
	if phase == LOBBY:
		say("IN_LOBBY")
		if lobby_since < 0:
			lobby_since = now_ms
		var seated := (game.call("roster") as Array).size()
		var since := now_ms - lobby_since
		if role == "host":
			if seated == 2 and now_ms - pressed_at > 400:
				pressed_at = now_ms
				game.call("on_start")
				if not tapped:
					say("START_REFUSED_NOBODY_READY")
					tapped = true
					tap("ready")
				elif not said("GUEST_SHOULD_BE_READY"):
					say("START_REFUSED_GUEST_NOT_READY")
		elif not tapped and since > 3000:
			tapped = true
			tap("ready")
			say("SAID_READY")
		# The player list marks a ready player with a filled lamp.
		var filled := 0
		var empty := 0
		for line in texts_in("Lobby"):
			if line.begins_with("●"):
				filled += 1
			if line.begins_with("○"):
				empty += 1
		if filled == 1 and empty == 1:
			say("ONE_LAMP_LIT")
		return false
	if playing() and nodes_with_script("player.odin").size() == 2:
		say("PLAYING_WITH_TWO_SQUARES")
	return said("PLAYING_WITH_TWO_SQUARES")
