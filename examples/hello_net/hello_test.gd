extends SceneTree

# Two-window test driver for examples/hello_net. run.sh starts one headless
# process per window; ROLE names this window (host or guest) and the
# HELLO_ROLE launch setting tells the game which session role to take. The
# driver reads everything through the generated test probes
# (probe_phase, probe_me, probe_room_code, probe_player_*), which are left out
# of exported builds, and prints the lines run.sh checks. Both squares start
# at the scene's spawn points; the host then walks right and the guest
# watches the walk arrive over the network. On every frame of play, each
# square's node stands at its replicated position.

const PLAYING := 3 # kboot.Boot_Phase.Playing
const TIMEOUT_MS := 30000

var game: Node = null
var role := ""
var phase := "boot"
var t0 := 0
var start_x := -1.0
var walking := false
var frames_checked := 0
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

# The replicated position of the square with net id `id`.
func field_position(id: int) -> Vector2:
	return Vector2(game.probe_player_x(id), game.probe_player_y(id))

# Squares 1 and 2 (the host's and the guest's) start at the first and second
# Marker2D under Spawns.
func at_spawn_points() -> bool:
	var points: Array = game.get_node("Spawns").get_children()
	return field_position(1).distance_to(points[0].position) < 0.01 \
		and field_position(2).distance_to(points[1].position) < 0.01

# The nodes of squares 1 and 2 show their replicated positions: each position
# has its own body under World standing on it.
func nodes_show_fields() -> bool:
	var unmatched: Array = game.get_node("World").get_children()
	for id in [1, 2]:
		var hit = null
		for body in unmatched:
			if body.position.distance_to(field_position(id)) < 0.01:
				hit = body
				break
		if hit == null:
			return false
		unmatched.erase(hit)
	return true

func _process(_delta: float) -> bool:
	var now := Time.get_ticks_msec()
	if now - t0 > TIMEOUT_MS:
		print(role.to_upper(), "_FAIL: timeout in phase ", phase)
		quit(1); return true
	report_session()
	if phase != "boot":
		if not nodes_show_fields():
			print(role.to_upper(), "_FAIL: a square's node is not at its replicated position")
			quit(1); return true
		frames_checked += 1
	match phase:
		"boot":
			# Both squares up on this screen (the guest's is spawned when it joins).
			# Both squares exist and play has begun. An authority's own first spawn
			# turns the phase to Playing on its next network frame, so the squares
			# can exist one frame before the lobby hides.
			if game.probe_player_count() == 2 and game.probe_phase() == PLAYING:
				var colors: Array[Color] = []
				for body in game.get_node("World").get_children():
					colors.append(body.get_node("Skin").color)
				if not (colors.size() == 2 and Color(0.3, 0.7, 0.9, 1) in colors and Color(0.5, 0.9, 0.4, 1) in colors):
					print(role.to_upper(), "_FAIL: initialized birth colors missing")
					quit(1); return true
				print("HELLO_BORN_PRESENTATION_OK")
				if not (at_spawn_points() and nodes_show_fields()):
					print(role.to_upper(), "_FAIL: the squares did not start at the spawn points")
					quit(1); return true
				print("HELLO_SPAWN_POINTS_OK")
				# The default flow hides the lobby once play begins.
				if game.get_node("BootUi/Lobby").visible:
					print(role.to_upper(), "_FAIL: the lobby is still showing during play")
					quit(1); return true
				print("HELLO_LOBBY_HIDDEN_OK")
				print("HELLO_TWO_UP me=", game.probe_my_player())
				phase = "watch"; t0 = now
		"watch":
			if role == "host":
				if not walking and now - t0 > 1000:
					# A second after both squares are up, so the guest has seen
					# them at their spawn points: walk right; the guest watches.
					Input.action_press("ui_right")
					walking = true; t0 = now
				elif walking and now - t0 > 3000:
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
			print("HELLO_NODES_FOLLOW_OK frames=%d" % frames_checked)
			print(role.to_upper(), "_DONE")
			quit(0); return true
	return false
