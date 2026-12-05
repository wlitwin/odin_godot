extends SceneTree

# Holds the Right arrow for two and a half seconds of fixed ticks, so the first
# player walks from its start into the first wall in its way, then prints where
# it stopped. level.py runs it with --fixed-fps 60 on copies of the arena. The
# key goes through Godot's input, so it reaches whichever action the game binds
# it to. When the game refused its arena at ready, the status label says so and
# the driver prints that instead.

var game: Node
var frames := 0


func _initialize() -> void:
	game = load("res://hello.tscn").instantiate()
	root.add_child(game)


func right(down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_RIGHT
	event.physical_keycode = KEY_RIGHT
	event.pressed = down
	Input.parse_input_event(event)


func _process(_dt: float) -> bool:
	frames += 1
	var status: String = game.get_node("Status").text
	if status.begins_with("Cannot start: "):
		print("LEVEL_HELLO_STATUS ", status)
		return true
	if frames == 2:
		right(true)
	if frames < 150:
		return false
	right(false)
	print("LEVEL_HELLO_WALK x=", game.probe_x(), " tick=", game.probe_tick())
	return true
