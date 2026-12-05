extends SceneTree

var game: Node
var role := OS.get_environment("REPLAY_STARTER_ROLE")
var directory := OS.get_environment("REPLAY_DOOR_BARRIER")
var phase := "connect"
var deadline := Time.get_ticks_msec() + 35000
var stage_time := 0
var capture := AudioEffectCapture.new()
var audible := false
var settled_opener := 0

func mark(label: String, value := "") -> void:
	var file := FileAccess.open(directory.path_join(role + "-" + label), FileAccess.WRITE)
	file.store_string(value)
	file.close()

func all_marked(label: String) -> bool:
	for actor in ["host", "join", "watch"]:
		if not FileAccess.file_exists(directory.path_join(actor + "-" + label)):
			return false
	return true

func _initialize() -> void:
	capture.buffer_length = 0.5
	AudioServer.add_bus_effect(0, capture)
	game = load("res://main.tscn").instantiate()
	root.add_child(game)

func finish(code: int, message: String) -> void:
	phase = "closing"
	print(message)
	game.queue_free()
	AudioServer.remove_bus_effect(0, 0)
	await create_timer(0.3).timeout
	quit(code)

func _process(_dt: float) -> bool:
	if phase == "closing":
		return false
	if Time.get_ticks_msec() > deadline or not game.has_method("unlock"):
		finish(1, "DOOR_FAIL %s phase=%s (door methods and observations required)" % [role, phase])
		return false
	for sample in capture.get_buffer(capture.get_frames_available()):
		if absf(sample.x) + absf(sample.y) > 0.0001:
			audible = true
	if game.probe("ready") != 1:
		return false
	var keys := int(game.probe("keys"))
	var opener := int(game.probe("opener"))
	var sounds := int(game.probe("sounds"))
	if not ((keys == 1 and opener == 0) or (keys == 0 and opener in [1, 2])) or sounds < 0 or sounds > 1:
		finish(1, "DOOR_FAIL %s inconsistent state keys=%d opener=%d sounds=%d" % [role, keys, opener, sounds])
		return false
	match phase:
		"connect":
			if opener != 0 or sounds != 0:
				finish(1, "DOOR_FAIL did not start locked and silent")
				return false
			mark("ready")
			phase = "far"
		"far":
			if not all_marked("ready"): return false
			if role != "watch": game.unlock()
			stage_time = Time.get_ticks_msec()
			phase = "approach"
		"approach":
			if Time.get_ticks_msec() - stage_time < 450: return false
			if opener != 0 or sounds != 0 or audible:
				finish(1, "DOOR_FAIL out-of-reach request opened door or played audio")
				return false
			if role != "watch": game.move(1 if role == "host" else -1)
			phase = "moving"
		"moving":
			if role != "watch":
				if absi(int(game.probe("x")) - int(game.get_node("Coin").position.x)) > 17: return false
				game.move(0)
			mark("near")
			phase = "contest"
		"contest":
			if not all_marked("near"): return false
			if role != "watch":
				game.unlock()
				game.unlock()
			phase = "observe"
		"observe":
			if opener == 0 or sounds != 1 or not audible: return false
			settled_opener = opener
			if role != "watch": game.unlock()
			stage_time = Time.get_ticks_msec()
			phase = "settle"
		"settle":
			if opener != settled_opener or sounds != 1:
				finish(1, "DOOR_FAIL settled door changed")
				return false
			if Time.get_ticks_msec() - stage_time < 700: return false
			mark("settled", str(opener))
			phase = "done"
		"done":
			if all_marked("settled"):
				finish(0, "DOOR_OK %s opener=%d sounds=%d pcm=true" % [role, opener, sounds])
	return false
