extends SceneTree

# The shared part of every Kit how-to driver. One headless process is one
# window; ROLE names it (host or guest) and the HELLO_ROLE launch setting
# gives the game its session role. A recipe's driver extends this script and
# writes step(): it reads the game through the generated test probes and the
# scene tree, presses input actions the way a player would, and prints one
# upper-case line per fact its act.sh checks.

const PLAYING := 3 # kboot.Boot_Phase.Playing
const ACTIONS := ["move_left", "move_right", "move_up", "move_down"]

var game: Node = null
var role := ""
var timeout_ms := 30000
var linger_ms := 1500
var _t0 := 0
var _said := {}
var _done_at := -1
var _tapped: Array[String] = []

func main_scene() -> String:
	return "res://hello.tscn"

func _initialize() -> void:
	role = OS.get_environment("ROLE")
	if role == "":
		role = "host"
	game = (load(main_scene()) as PackedScene).instantiate()
	configure()
	get_root().add_child(game)
	_t0 = Time.get_ticks_msec()

# Set exported properties on the game node before it enters the tree, the way
# the Inspector would have saved them in the scene.
func configure() -> void:
	pass

# What the window does each frame, in the recipe's driver. Return true when
# everything this window should see has been seen.
func step(_now_ms: int) -> bool:
	return true

func _process(_delta: float) -> bool:
	var now := Time.get_ticks_msec() - _t0
	for action in _tapped:
		Input.action_release(action)
	_tapped.clear()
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
	if playing():
		say("PLAYING")
	if step(now):
		stop()
		print(role.to_upper(), "_DONE")
		_done_at = now
	return false

# Print "<ROLE>_<text>" the first time it is called with this text.
func say(text: String) -> void:
	if _said.has(text):
		return
	_said[text] = true
	print(role.to_upper(), "_", text)

func said(text: String) -> bool:
	return _said.has(text)

func playing() -> bool:
	return int(game.call("probe_phase")) == PLAYING and int(game.call("probe_my_player")) != 0

func my_position() -> Vector2:
	return Vector2(float(game.call("probe_player_x", 0)), float(game.call("probe_player_y", 0)))

# Every node in the game whose script file ends with `script_file`, for
# example "coin.odin".
func nodes_with_script(script_file: String) -> Array[Node]:
	var found: Array[Node] = []
	var pending: Array[Node] = [game]
	while not pending.is_empty():
		var node: Node = pending.pop_back()
		var script: Script = node.get_script()
		if script != null and script.resource_path.ends_with(script_file):
			found.append(node)
		pending.append_array(node.get_children())
	return found

# The text of every label under the node called `node_name`, for example the
# stock "Chat" box or "Scoreboard".
func texts_in(node_name: String) -> Array[String]:
	var texts: Array[String] = []
	var top := game.find_child(node_name, true, false)
	if top == null:
		return texts
	var pending: Array[Node] = [top]
	while not pending.is_empty():
		var node: Node = pending.pop_front()
		if node is Label:
			texts.append((node as Label).text)
		pending.append_array(node.get_children())
	return texts

# Hold the movement actions that take this window's square toward `target`.
# Returns true once it is within `near` pixels, and lets the keys go.
func walk_to(target: Vector2, near := 3.0) -> bool:
	var offset := target - my_position()
	if offset.length() <= near:
		stop()
		return true
	_hold("move_left", offset.x < -1.0)
	_hold("move_right", offset.x > 1.0)
	_hold("move_up", offset.y < -1.0)
	_hold("move_down", offset.y > 1.0)
	return false

# Press an action for one frame, as a key tap does.
func tap(action: String) -> void:
	Input.action_press(action)
	_tapped.append(action)

func stop() -> void:
	for action in ACTIONS:
		Input.action_release(action)

func _hold(action: String, down: bool) -> void:
	if down:
		Input.action_press(action)
	else:
		Input.action_release(action)
