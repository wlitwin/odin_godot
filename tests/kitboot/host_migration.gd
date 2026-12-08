extends SceneTree

# Driver for the "host migration by the setting" act of examples/hello_net
# (tests/kitboot/host_migration.sh). The game is used as it is, with one
# change a designer would make in the Inspector: the Session group's Host
# Migration is ticked. It declares no migration hooks and tags no fields.
# ROLE names the window:
#
#   host     hosts; the act kills its process once both guests play.
#   walker   a guest. Some seconds after the file KILLED_FILE appears it must
#            still be playing, with two players connected, and its square
#            walks to the right.
#   watcher  the other guest. It must be in the same state and see a square
#            move.
#
# One of the two guests became the host and the other rejoined it; which one
# does not matter here. A game that had ended would be at the menu, and a
# frozen one would show no square moving.

const PLAYING := 3 # kboot.Boot_Phase.Playing
const TIMEOUT_MS := 60000
const SETTLE_MS := 16000 # the loss is noticed after a timeout, then the hand-over runs
const WALK_MS := 2500

var game: Node = null
var role := ""
var t0 := 0
var said := {}
var killed_at := -1
var before: Array = []
var walking := false

func _initialize() -> void:
	role = OS.get_environment("ROLE")
	game = (load("res://hello.tscn") as PackedScene).instantiate()
	# What ticking Host Migration in the Inspector saves in the scene.
	game.set("session_host_migration", true)
	get_root().add_child(game)
	t0 = Time.get_ticks_msec()

func say(text: String) -> void:
	if not said.has(text):
		said[text] = true
		print(role.to_upper(), "_", text)

# The x of every square, in order.
func squares() -> Array:
	var places := []
	var pending: Array[Node] = [game]
	while not pending.is_empty():
		var node: Node = pending.pop_back()
		var script: Script = node.get_script()
		if script != null and script.resource_path.ends_with("player.odin"):
			places.append(int(round((node as Node2D).position.x)))
		pending.append_array(node.get_children())
	places.sort()
	return places

func connected() -> int:
	var count := 0
	for row in game.call("roster"):
		if row.connected:
			count += 1
	return count

func _process(_delta: float) -> bool:
	var now := Time.get_ticks_msec() - t0
	if now > TIMEOUT_MS:
		print(role.to_upper(), "_FAIL: timed out; said ", said.keys())
		quit(1)
		return true
	if role == "host":
		return false
	var phase := int(game.call("probe_phase"))
	if phase == PLAYING and connected() == 3:
		say("THREE_PLAYING")
	if killed_at < 0 and FileAccess.file_exists(OS.get_environment("KILLED_FILE")):
		killed_at = now
	if killed_at < 0 or now - killed_at < SETTLE_MS:
		return false
	if not walking:
		walking = true
		before = squares()
		if phase == PLAYING and connected() == 2:
			say("STILL_PLAYING_WITH_TWO")
		else:
			print(role.to_upper(), "_FAIL: phase=%d connected=%d after the host was lost" % [phase, connected()])
		if role == "walker":
			Input.action_press("move_right")
		return false
	if now - killed_at >= SETTLE_MS + WALK_MS:
		Input.action_release("move_right")
		if squares() != before:
			say("A_SQUARE_MOVED")
		quit(0)
		return true
	return false
