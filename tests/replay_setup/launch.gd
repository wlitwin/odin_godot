extends SceneTree

# Runs one starter instance for godot.py. REPLAY_SETUP_CASE selects the check:
# "rejected" prints the status label of a starter whose launch settings are
# refused, "host" and "join" play one pickup as a pair and print the shared
# state they reach, and "inspector" prints the Session group as the Inspector
# lists it. The starter reads its own role, port and address; this driver only
# acts and observes. REPLAY_SETUP_DIR holds the pair's done files, and
# REPLAY_SETUP_SCENE names a scene to load instead of main.tscn.

var game: Node
var check := ""
var directory := ""
var started := 0
var phase := "wait"
var closing := false

func _initialize() -> void:
	check = OS.get_environment("REPLAY_SETUP_CASE")
	directory = OS.get_environment("REPLAY_SETUP_DIR")
	var scene := OS.get_environment("REPLAY_SETUP_SCENE")
	game = load(scene if scene != "" else "res://main.tscn").instantiate()
	if check == "inspector":
		print_session_group()
		game.free()
		game = null
		closing = true # _process may still run once before quit takes effect
		quit(0)
		return
	root.add_child(game)
	started = Time.get_ticks_msec()

# The Session group header with its name prefix and first row, then each of the
# group's rows with its hint string and the value the scene saves.
func print_session_group() -> void:
	var props := game.get_property_list()
	for i in props.size():
		var p: Dictionary = props[i]
		if p.usage & PROPERTY_USAGE_GROUP and p.name == "Session" and i + 1 < props.size():
			print("REPLAY_SETUP_SESSION prefix=%s first=%s" % [p.hint_string, props[i + 1].name])
		if p.name in ["session_role", "session_port", "session_address"]:
			print("REPLAY_SETUP_ROW %s|%s|%s" % [p.name, p.hint_string, str(game.get(p.name))])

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
			if abs(game.probe("x") - game.get_node("Coin").position.x) > 18:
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
			for peer in ["host", "join"]:
				if not FileAccess.file_exists(directory.path_join(peer + ".done")):
					return false
			finish(0)
	return false
