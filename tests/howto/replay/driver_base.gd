extends SceneTree

# The shared part of every Replay how-to driver. One headless process is one
# window of the game; ROLE names it (host or guest) and the game's role launch
# setting (REPLAY_STARTER_ROLE for the starter) gives it its session role. A
# recipe's driver extends this script and writes step(): it drives the game
# through the game's own methods (move, take, probe) and prints one
# upper-case line per fact its act.sh checks.

var game: Node = null
var role := ""
var timeout_ms := 30000
var linger_ms := 1500
var _t0 := 0
var _said := {}
var _done_at := -1

func _initialize() -> void:
	role = OS.get_environment("ROLE")
	if role == "":
		role = "host"
	game = (load("res://main.tscn") as PackedScene).instantiate()
	get_root().add_child(game)
	_t0 = Time.get_ticks_msec()

# What the window does each frame, in the recipe's driver. Return true when
# everything this window should see has been seen.
func step(_now_ms: int) -> bool:
	return true

func _process(_delta: float) -> bool:
	var now := Time.get_ticks_msec() - _t0
	if _done_at >= 0:
		# Stay a moment so the other window can still see this one's last state.
		if now - _done_at >= linger_ms:
			quit(0)
			return true
		return false
	if now > timeout_ms:
		print(role.to_upper(), "_FAIL: timed out; said ", _said.keys())
		quit(1)
		return true
	if ready():
		say("READY")
	if step(now):
		stop()
		print(role.to_upper(), "_DONE")
		_done_at = now
	return false

# Let go of the movement keys. The starter's move takes one direction; a
# driver for a game whose move differs writes its own.
func stop() -> void:
	game.call("move", 0)

# Print "<ROLE>_<text>" the first time it is called with this text.
func say(text: String) -> void:
	if _said.has(text):
		return
	_said[text] = true
	print(role.to_upper(), "_", text)

func said(text: String) -> bool:
	return _said.has(text)

# A value of the accepted game state, through the starter's probe method.
func probe(key: String) -> int:
	return int(game.call("probe", key))

# True once this window has received game state and holds a seat.
func ready() -> bool:
	return probe("ready") == 1 and probe("seat") > 0

# Walk this window's player toward `x`. Returns true when it is within 3.
func walk_to(x: int) -> bool:
	var offset := x - probe("x")
	if abs(offset) <= 3:
		game.call("move", 0)
		return true
	game.call("move", 1 if offset > 0 else -1)
	return false

# The text of the starter's status label.
func status() -> String:
	return (game.get_node("Status") as Label).text
