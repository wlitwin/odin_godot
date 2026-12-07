extends SceneTree

# One window of the test. run.sh starts this script twice: ROLE says which
# window this is, and the game's own launch settings (HELLO_ROLE, HELLO_PORT)
# make it host or join. The script plays the way a player would, by holding
# input actions, reads the game through its test probes, and prints one line
# per fact. run.sh decides pass or fail from those lines.

const PLAYING := 3 # kboot.Boot_Phase.Playing
const TIMEOUT_MS := 20000
const LINGER_MS := 1500

var game: Node
var role := OS.get_environment("ROLE")
var started := Time.get_ticks_msec()
var finished := -1
var first_x := -1.0
var announced := false

func _initialize() -> void:
	# The real main scene, as the player gets it.
	game = (load("res://hello.tscn") as PackedScene).instantiate()
	get_root().add_child(game)

func _process(_delta: float) -> bool:
	var now := Time.get_ticks_msec() - started

	# A window that has seen everything stays a moment before it quits: what
	# it sent last is still on its way to the other window.
	if finished >= 0:
		if now - finished > LINGER_MS:
			quit(0)
			return true
		return false

	if now > TIMEOUT_MS:
		print(role.to_upper(), "_FAIL timed out")
		quit(1)
		return true

	# Generated probes: the phase, how many squares this window has, and the
	# fields of a square (0 means this window's own).
	if int(game.call("probe_phase")) != PLAYING:
		return false

	# run.sh waits for this line before it starts the guest.
	if not announced:
		announced = true
		print(role.to_upper(), "_PLAYING")

	if int(game.call("probe_player_count")) < 2:
		return false

	if role == "guest":
		# Hold the key down, as a player would.
		Input.action_press("move_right")
		if float(game.call("probe_player_x", 0)) > 600.0:
			done("GUEST_WALKED_RIGHT")
		return false

	# The host watches the guest's square.
	var guest_x := other_square_x()
	if first_x < 0.0:
		first_x = guest_x
	if guest_x > first_x + 60.0:
		done("HOST_SAW_GUEST_WALK from=%d to=%d" % [first_x, guest_x])
	return false

func done(fact: String) -> void:
	print(fact)
	print(role.to_upper(), "_DONE")
	finished = Time.get_ticks_msec() - started

# The x of the square that is not this window's own, read from its node.
func other_square_x() -> float:
	var mine := float(game.call("probe_player_x", 0))
	for node in game.find_children("*", "Node2D", true, false):
		var script: Script = node.get_script()
		if script != null and script.resource_path.ends_with("player.odin") and abs(node.position.x - mine) > 1.0:
			return node.position.x
	return mine
