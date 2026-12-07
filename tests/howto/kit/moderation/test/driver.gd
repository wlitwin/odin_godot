extends "res://howto_driver_base.gd"

# PART says what this window does:
#   (host)   waits for the file KICK_FILE, then locks the room and kicks
#            player 2; finishes when the file DONE_FILE appears.
#   member   joins, plays, and is kicked: it ends in the lobby with no
#            squares left and the reason on the status line, and the line
#            still gives that reason a second later.
#   refused  tries to join and is turned away: it stays in the lobby with the
#            reason on the status line.

const MENU := 0 # kboot.Boot_Phase.Menu
const REASONS := ["The room is full", "The host locked the room", "Removed from the room"]
var part := OS.get_environment("PART")
var acted := false
var out_at := -1

func reason_shown() -> String:
	for line in texts_in("Lobby"):
		if REASONS.has(line):
			return line
	return ""

func step(now_ms: int) -> bool:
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
		if not said("TWO_SQUARES") or int(game.call("probe_phase")) != MENU:
			return false
		if reason_shown() == "" or not nodes_with_script("player.odin").is_empty():
			return false
		if out_at < 0:
			out_at = now_ms
		# The connection closing after the kick must not replace the reason.
		if now_ms - out_at < 1000:
			return false
		say("OUT: " + reason_shown())
		return true
	if int(game.call("probe_phase")) == MENU and reason_shown() != "":
		say("REFUSED: " + reason_shown())
		return true
	return false
