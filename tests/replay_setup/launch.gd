extends SceneTree

# Runs one starter instance for godot.py. REPLAY_SETUP_CASE selects the check:
# "rejected" prints the status label of a starter whose launch settings are
# refused, "host" and "client" play one pickup as a pair and print the shared
# state they reach. The starter reads its own role, port and address; this
# driver only acts and observes. REPLAY_SETUP_DIR holds the pair's done files.

var game: Node
var check := ""
var directory := ""
var started := 0
var phase := "wait"
var closing := false

func _initialize() -> void:
	check = OS.get_environment("REPLAY_SETUP_CASE")
	directory = OS.get_environment("REPLAY_SETUP_DIR")
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	started = Time.get_ticks_msec()

func finish(code: int, reason := "") -> void:
	if closing:
		return
	closing = true
	if reason != "":
		print("REPLAY_SETUP_FAIL ", check, " ", reason)
	game.queue_free()
	game = null
	await process_frame
	# Stopped audio playback is released on a later mixer cycle.
	await create_timer(0.25).timeout
	await process_frame
	quit(code)

func _process(_dt: float) -> bool:
	if closing:
		return false
	if Time.get_ticks_msec() - started > 30000:
		finish(1, "timeout in " + phase)
		return false
	if check == "rejected":
		var status: Label = game.get_node("Status")
		print("REPLAY_SETUP_STATUS ", status.text)
		if game.probe("ready") != 0:
			finish(1, "a refused launch opened a session")
		elif status.get_rect().end.x > root.get_visible_rect().size.x:
			finish(1, "the refusal extends past the viewport")
		else:
			finish(0)
		return false
	if game.probe("ready") != 1:
		return false
	match phase:
		"wait":
			var seat: int = game.probe("seat")
			if seat == 0:
				return false
			if seat != (1 if check == "host" else 2):
				finish(1, "seat %d" % seat)
				return false
			if check == "host":
				print("REPLAY_SETUP_HOST_READY")
				phase = "observe"
			else:
				game.move(-1)
				phase = "move"
		"move":
			if abs(game.probe("x") - 320) > 18:
				return false
			game.move(0)
			game.take()
			phase = "observe"
		"observe":
			if game.probe("coin") != 0 or game.probe("bag2") != 1:
				return false
			print("REPLAY_SETUP_PEER seat=%d coin=%d bag1=%d bag2=%d" % [
				game.probe("seat"), game.probe("coin"), game.probe("bag1"), game.probe("bag2")])
			var done := FileAccess.open(directory.path_join(check + ".done"), FileAccess.WRITE)
			done.store_string("done")
			done.close()
			phase = "done"
		"done":
			for peer in ["host", "client"]:
				if not FileAccess.file_exists(directory.path_join(peer + ".done")):
					return false
			finish(0)
	return false
