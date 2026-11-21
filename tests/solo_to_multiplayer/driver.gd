extends SceneTree

var game: Node
var role := OS.get_environment("SHOP_ROLE")
var scenario := OS.get_environment("SHOP_CASE")
var folder := OS.get_environment("SHOP_BARRIER")
var phase := "start"
var deadline := Time.get_ticks_msec() + 22000
var capture := AudioEffectCapture.new()
var heard := false
var partial_frames := 0
var peak_starts := 0
var history: Array[int] = []
var settle_at := 0
var frames := 0
var balance: Array[int] = []

func _initialize() -> void:
	capture.buffer_length = 0.5
	AudioServer.add_bus_effect(0, capture)
	game = load("res://main.tscn").instantiate()
	root.add_child(game)

func mark(label: String) -> void:
	var f := FileAccess.open(folder.path_join(role + "-" + label), FileAccess.WRITE)
	f.store_line(label)
	f.close()

func seen(peer: String, label: String) -> bool:
	return FileAccess.file_exists(folder.path_join(peer + "-" + label))

func finish(reason: String) -> void:
	phase = "closing"
	var report := {"role":role, "scenario":scenario, "frames":frames, "partial_frames":partial_frames,
		"sound_starts":peak_starts, "audible_pcm":heard, "visible_winners":history, "final":balance, "error":reason}
	var file := FileAccess.open(folder.path_join(role + ".json"), FileAccess.WRITE)
	file.store_line(JSON.stringify(report))
	file.close()
	game.queue_free()
	AudioServer.remove_bus_effect(0,0)
	await create_timer(0.3).timeout
	quit(0 if reason.is_empty() else 1)

func _process(_dt: float) -> bool:
	if phase == "closing": return false
	if Time.get_ticks_msec() > deadline:
		finish("timeout during " + phase)
		return false
	if not game.has_method("read") or not game.has_method("buy"):
		finish("missing read or buy entry point")
		return false
	for sample in capture.get_buffer(capture.get_frames_available()):
		if absf(sample.x) + absf(sample.y) > 0.0001: heard = true
	if game.read("ready",0) != 1: return false
	var seat := int(game.read("seat",0))
	if seat != (2 if role == "client" else 1):
		finish("unexpected player seat")
		return false
	frames += 1
	var stock := int(game.read("stock",0))
	var g1 := int(game.read("gems",1))
	var g2 := int(game.read("gems",2))
	var b1 := int(game.read("torches",1))
	var b2 := int(game.read("torches",2))
	balance = [stock,g1,b1,g2,b2]
	if stock < 0 or g1 < 0 or g2 < 0 or b1 < 0 or b2 < 0 or stock+b1+b2 != 1 or g1+b1 != 1 or g2+b2 != int(role != "solo"):
		partial_frames += 1
	var starts := int(game.read("sounds",0))
	peak_starts = maxi(peak_starts, starts)
	var winner := 1 if b1 == 1 else (2 if b2 == 1 else 0)
	if history.is_empty() or history.back() != winner: history.append(winner)
	match phase:
		"start":
			if stock != 1 or starts != 0:
				finish("fresh shop must be stocked and silent")
				return false
			mark("ready")
			phase = "request"
		"request":
			if role != "solo" and not (seen("host","ready") and seen("client","ready")): return false
			if role == "host" and scenario == "race" and not seen("client","issued"): return false
			if role != "host" or scenario == "race":
				game.buy()
				game.buy()
			mark("issued")
			phase = "observe"
		"observe":
			if winner == 0 or not heard or starts < 1: return false
			if scenario == "guest" and winner != 2:
				finish("a remote-only purchase credited the wrong buyer")
				return false
			game.buy()
			settle_at = Time.get_ticks_msec() + 900
			phase = "settle"
		"settle":
			if Time.get_ticks_msec() < settle_at: return false
			mark("settled")
			if role != "solo" and not (seen("host","settled") and seen("client","settled")): return false
			if stock != 0 or winner == 0 or starts != 1 or peak_starts != 1 or partial_frames != 0:
				finish("partial transfer, wrong stock or duplicate feedback")
				return false
			game.set_process(false)
			multiplayer_poll = false
			mark("end")
			phase = "end"
		"end":
			if role == "solo" or (seen("host","end") and seen("client","end")): finish("")
	return false
