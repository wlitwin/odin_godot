extends SceneTree

# Two-window test driver for examples/hello_net. run.sh starts one headless
# process per window; ROLE names this window (host or guest) and the
# HELLO_ROLE launch setting tells the game which session role to take. The
# driver reads everything through the generated test probes
# (probe_phase, probe_me, probe_room_code, probe_player_*), which are left out
# of exported builds, and prints the lines run.sh checks. The host walks
# right; the guest watches the walk arrive over the network.

const PLAYING := 3 # kboot.Boot_Phase.Playing
const TIMEOUT_MS := 30000

var game: Node = null
var role := ""
var phase := "boot"
var t0 := 0
var start_x := -1.0
var said := {}

func _initialize() -> void:
	role = OS.get_environment("ROLE")
	if role == "": role = "host"
	var scene: PackedScene = load("res://hello.tscn")
	game = scene.instantiate()
	get_root().add_child(game)
	t0 = Time.get_ticks_msec()
	print(role.to_upper(), "_BOOT")

# Print `line` the first time `key` is reported.
func once(key: String, line: String) -> void:
	if not said.has(key):
		said[key] = true
		print(line)

# The session milestones the game itself no longer prints.
func report_session() -> void:
	if game.probe_me() != 0:
		once("seated", "HELLO_SEATED me=%d" % game.probe_me())
	if game.probe_phase() == PLAYING:
		once("started", "HELLO_STARTED")
	if game.probe_room_code() != "":
		once("code", "HELLO_CODE room=%s" % game.probe_room_code())

func _process(_delta: float) -> bool:
	var now := Time.get_ticks_msec()
	if now - t0 > TIMEOUT_MS:
		print(role.to_upper(), "_FAIL: timeout in phase ", phase)
		quit(1); return true
	report_session()
	match phase:
		"boot":
			# Both squares up on this screen (the guest's is spawned when it joins).
			if game.probe_player_count() == 2:
				var colors: Array[Color] = []
				for body in game.get_node("World").get_children():
					colors.append(body.get_node("Skin").color)
				if not (colors.size() == 2 and Color(0.3, 0.7, 0.9, 1) in colors and Color(0.5, 0.9, 0.4, 1) in colors):
					print(role.to_upper(), "_FAIL: initialized birth colors missing")
					quit(1); return true
				print("HELLO_BORN_PRESENTATION_OK")
				# The default flow hides the lobby once play begins.
				if game.get_node("BootUi/Lobby").visible:
					print(role.to_upper(), "_FAIL: the lobby is still showing during play")
					quit(1); return true
				print("HELLO_LOBBY_HIDDEN_OK")
				print("HELLO_TWO_UP me=", game.probe_my_player())
				phase = "watch"; t0 = now
				if role == "host":
					Input.action_press("ui_right") # walk right; the guest watches
		"watch":
			if role == "host":
				if now - t0 > 3000:
					Input.action_release("ui_right")
					print("HELLO_WALKED x=%.0f" % game.probe_player_x(0))
					phase = "done"
			else:
				# The OTHER square: two players' squares are net ids 1 and 2.
				var other: int = 2 if game.probe_my_player() == 1 else 1
				if start_x < 0.0:
					start_x = game.probe_player_x(other)
				elif game.probe_player_x(other) - start_x > 60.0:
					print("HELLO_SAW_WALK d=%.0f" % (game.probe_player_x(other) - start_x))
					phase = "done"
		"done":
			print(role.to_upper(), "_DONE")
			quit(0); return true
	return false
