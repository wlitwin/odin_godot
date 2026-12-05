extends SceneTree

# Walks the first player of a solo starter to LEVEL_TARGET, takes, and prints
# the board half a second later. level.py runs it on an intact main.tscn and on
# one whose Coin node has moved.

var game: Node
var target := 0
var phase := "wait"
var waited := 0
var closing := false


func _initialize() -> void:
	target = int(OS.get_environment("LEVEL_TARGET"))
	game = load("res://main.tscn").instantiate()
	root.add_child(game)


func finish() -> void:
	closing = true
	# The flash anchor is kept at the Coin node by a RemoteTransform2D in the scene.
	print("LEVEL_STARTER x=%d coin=%d bag1=%d flash_at=%d coin_at=%d" % [game.probe("x"), game.probe("coin"), game.probe("bag1"),
		int(game.get_node("Effects").global_position.x), int(game.get_node("Coin").global_position.x)])
	game.queue_free()
	game = null
	await process_frame
	# Stopped audio playback is released on a later mixer cycle.
	await create_timer(0.25).timeout
	await process_frame
	quit(0)


func _process(_dt: float) -> bool:
	if closing:
		return false
	match phase:
		"wait":
			if game.probe("ready") == 1 and game.probe("seat") == 1:
				phase = "walk"
		"walk":
			var x: int = game.probe("x")
			if abs(x - target) <= 2:
				game.move(0)
				game.take()
				phase = "settle"
			else:
				game.move(1 if target > x else -1)
		"settle":
			waited += 1
			if waited == 30:
				finish()
	return false
