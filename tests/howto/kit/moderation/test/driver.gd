extends "res://howto_driver_base.gd"

# PART says what this window does:
#   (host)   waits for the file KICK_FILE, then locks the room and kicks
#            player 2; finishes when the file DONE_FILE appears.
#   member   joins, plays, and is kicked: it ends in the lobby with the
#            reason on the status line.
#   refused  tries to join and is turned away: it stays in the lobby with the
#            reason on the status line.

const MENU := 0 # kboot.Boot_Phase.Menu
const REASONS := ["The room is full", "The host locked the room", "Removed from the room"]
var part := OS.get_environment("PART")
var acted := false

func reason_shown() -> String:
	for line in texts_in("Lobby"):
		if REASONS.has(line):
			return line
	return ""

func step(_now_ms: int) -> bool:
	if role == "host":
		if playing() and nodes_with_script("player.odin").size() == 2:
			say("TWO_SQUARES")
		if not acted and FileAccess.file_exists(OS.get_environment("KICK_FILE")):
			acted = true
			game.call("lock", true)
			game.call("kick", 2, false)
			say("LOCKED_AND_KICKED")
		return FileAccess.file_exists(OS.get_environment("DONE_FILE"))
	if part == "member":
		if playing() and nodes_with_script("player.odin").size() == 2:
			say("TWO_SQUARES")
		if said("TWO_SQUARES") and int(game.call("probe_phase")) == MENU and reason_shown() != "":
			say("OUT: " + reason_shown())
			return true
		return false
	if int(game.call("probe_phase")) == MENU and reason_shown() != "":
		say("REFUSED: " + reason_shown())
		return true
	return false
