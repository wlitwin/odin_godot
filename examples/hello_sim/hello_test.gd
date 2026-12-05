extends SceneTree

# Two-window test driver for examples/hello_sim. Under 120ms injected latency
# the guest's own square moves the moment a key goes down (prediction), and
# the host's walk arrives on the delayed, interpolated view. The squares start
# at the scene's spawn points, and on every frame of play each square's node
# stands at its replicated position. ROLE names this window: host or
# guest for a listen server and its guest, server or player for a dedicated
# server and its players, watcher for a spectator of the dedicated game, and
# solo for a window that plays alone. The HELLO_ROLE launch setting tells the
# game which session role to take. Everything is read through the generated
# test probes, which are left out of exported builds.
#
# The walk starts a second after both squares are up, once every joined
# window's simulation has settled its lead, so the walk the authority applies
# comes from the inputs it receives during the walk, not from an input it
# accepted while the window was joining and holds.
#
# The windows end in the order a real game's do: the joined windows quit
# first, and the host or dedicated server keeps running until Godot lists no
# connected peer, then plays on for a second (the host walks its square back)
# before it quits. run.sh fails on any engine error a departing peer causes.

const PLAYING := 3 # kboot.Boot_Phase.Playing

var game: Node = null
var role := ""
var phase := "boot"
var t0 := 0
var press_x := -1.0
var start_x := -1.0
var frames_checked := 0
var said := {}

const TIMEOUT_MS := 30000

func _player_scenes(node: Node, counts: Dictionary) -> void:
	if node.scene_file_path in ["res://player.tscn", "res://player_diamond.tscn"]:
		counts[node.scene_file_path] = counts.get(node.scene_file_path, 0) + 1
	for child in node.get_children():
		_player_scenes(child, counts)

# A window that joined someone else's game: it predicts its own square and
# watches the other one arrive.
func joined() -> bool:
	return role == "guest" or role == "player"

# The net ids of the squares this window expects: its own alone in a solo
# game, both players' otherwise.
func squares() -> Array:
	return [1] if role == "solo" else [1, 2]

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

# The session milestones the game itself does not print.
func report_session() -> void:
	if game.probe_me() != 0:
		once("seated", "HELLO_SEATED me=%d" % game.probe_me())
	if game.probe_phase() == PLAYING:
		once("started", "HELLO_STARTED")

# The replicated position of the square with net id `id`.
func field_position(id: int) -> Vector2:
	return Vector2(game.probe_player_x(id), game.probe_player_y(id))

# Squares 1 and 2 (the first and second player's) start at the first and
# second Marker2D under Spawns. The authority checks both the moment the
# second one is up; a joined window checks its own, which it has not moved yet
# (the other player may already be walking).
func at_spawn_points() -> bool:
	var points: Array = game.get_node("Spawns").get_children()
	for id in squares():
		if joined() and id != game.probe_my_player():
			continue
		if field_position(id).distance_to(points[id - 1].position) >= 0.01:
			return false
	return true

# The nodes of squares 1 and 2 show their replicated positions: each position
# has its own body under World standing on it.
func nodes_show_fields() -> bool:
	var unmatched: Array = game.get_node("World").get_children()
	for id in squares():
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
	if role == "solo" or role == "watcher":
		return alone_or_watching(now)
	if phase != "boot":
		if not nodes_show_fields():
			print(role.to_upper(), "_FAIL: a square's node is not at its replicated position")
			quit(1); return true
		frames_checked += 1
	match phase:
		"boot":
			# Both squares exist and play has begun. An authority's own first spawn
			# turns the phase to Playing on its next network frame, so the squares
			# can exist one frame before the lobby hides.
			if game.probe_player_count() == 2 and game.probe_phase() == PLAYING:
				var scenes := {}
				_player_scenes(game, scenes)
				if scenes.get("res://player.tscn", 0) != 1 or scenes.get("res://player_diamond.tscn", 0) != 1:
					print("HELLO_FAIL scene variants ", scenes)
					quit(1); return true
				print("HELLO_VARIANTS_OK default=1 diamond=1")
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
				phase = "settle"; t0 = now
		"settle":
			if now - t0 > 1000:
				phase = "walk"; t0 = now
				press_x = game.probe_player_x(0)
				Input.action_press("move_right") # both roles walk their own square
		"walk":
			if joined() and now - t0 > 500 and press_x >= 0.0:
				# Half a second after the press, with 120ms of delay each way, a
				# square without prediction would still be waiting for the
				# server's reply. This one has already moved.
				var d: float = game.probe_player_x(0) - press_x
				if d > 40.0:
					print("HELLO_PREDICTED d=%.0f" % d)
					press_x = -2.0 # printed once
			if now - t0 > 3000:
				Input.action_release("move_right")
				print("HELLO_WALKED x=%.0f" % game.probe_player_x(0))
				phase = "watch"; t0 = now
		"watch":
			if not joined():
				# The joined windows check the other player's walk and quit
				# first; this window outlives them.
				phase = "outlive"; t0 = now
			else:
				var other: int = 2 if game.probe_my_player() == 1 else 1
				if start_x < 0.0:
					start_x = game.probe_player_x(other)
					phase = "done" # sampled after both walks have arrived
		"outlive":
			# The host and the dedicated server keep running their network
			# frame while the windows that joined them quit, as a game does
			# when its players leave. Every peer is gone once Godot lists none.
			if not game.multiplayer.get_peers().is_empty():
				return false
			print("HELLO_PEERS_LEFT")
			phase = "play_on"; t0 = now
			press_x = game.probe_player_x(0)
			Input.action_press("move_left") # back from the right edge the walk reached
		"play_on":
			# The host plays on alone for a second: its own square still moves.
			if now - t0 < 1000:
				return false
			Input.action_release("move_left")
			if role == "host":
				var d: float = press_x - game.probe_player_x(0)
				if d < 40.0:
					return fail("the host's square moved only %.0f after its guest left" % d)
				print("HELLO_PLAYED_ON d=%.0f" % d)
			phase = "done"
		"done":
			if joined():
				# How far the other square has moved from its spawn point.
				var other: int = 2 if game.probe_my_player() == 1 else 1
				var spawn: Vector2 = game.get_node("Spawns").get_child(other - 1).position
				print("HELLO_SAW_WALK x=%.0f d=%.0f" % [game.probe_player_x(other), game.probe_player_x(other) - spawn.x])
			print("HELLO_NODES_FOLLOW_OK frames=%d" % frames_checked)
			print(role.to_upper(), "_DONE")
			quit(0); return true
	return false

# Print a failure for this window and quit.
func fail(reason: String) -> bool:
	print(role.to_upper(), "_FAIL: ", reason)
	quit(1)
	return true

# The solo and watcher windows. Solo (HELLO_ROLE=solo) plays with no network:
# its one square starts at the first spawn point and moves when a key goes
# down. The watcher (HELLO_ROLE=watch) holds a spectator seat: it sees both
# players' squares and their walk arrive, and has no square of its own.
func alone_or_watching(now: int) -> bool:
	var count := squares().size()
	if phase != "boot":
		if not nodes_show_fields():
			return fail("a square's node is not at its replicated position")
		frames_checked += 1
	match phase:
		"boot":
			if game.probe_player_count() != count or game.probe_phase() != PLAYING:
				return false
			var scenes := {}
			_player_scenes(game, scenes)
			if scenes.get("res://player.tscn", 0) != 1 or scenes.get("res://player_diamond.tscn", 0) != count - 1:
				return fail("scene variants %s" % scenes)
			if role == "solo":
				if not (at_spawn_points() and nodes_show_fields()):
					return fail("the square did not start at its spawn point")
				print("HELLO_SPAWN_POINTS_OK")
			elif game.probe_my_player() != 0:
				return fail("the spectator has a square of its own")
			if game.get_node("BootUi/Lobby").visible:
				return fail("the lobby is still showing during play")
			print("HELLO_LOBBY_HIDDEN_OK")
			print("HELLO_SQUARES_UP count=%d mine=%d" % [count, game.probe_my_player()])
			phase = "walk"; t0 = now
			if role == "solo":
				press_x = game.probe_player_x(0)
				Input.action_press("move_right")
		"walk":
			if role == "solo":
				if now - t0 < 1500:
					return false
				Input.action_release("move_right")
				var d: float = game.probe_player_x(0) - press_x
				if d < 40.0:
					return fail("the solo square moved only %.0f" % d)
				print("HELLO_SOLO_WALKED d=%.0f" % d)
			else:
				# How far the players have walked from their spawn points.
				var points: Array = game.get_node("Spawns").get_children()
				var walked := 0.0
				for id in squares():
					walked = maxf(walked, game.probe_player_x(id) - points[id - 1].position.x)
				if walked < 40.0:
					return false
				print("HELLO_WATCHED_WALK d=%.0f" % walked)
			phase = "done"
		"done":
			print("HELLO_NODES_FOLLOW_OK frames=%d" % frames_checked)
			print(role.to_upper(), "_DONE")
			quit(0); return true
	return false
