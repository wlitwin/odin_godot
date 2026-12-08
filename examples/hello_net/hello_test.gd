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
#
# The scene's Session group drives the session: the driver checks that the
# Inspector lists it (a "Session" header carrying the `session_` prefix, its
# rows, and a "Scenes" subheader) and that the lobby shows the scene's title.
# SCENE names another scene to load, EXPECT_TITLE and EXPECT_MIN_PLAYERS the
# values it saves, and PRESS_START=1 makes the host wait, alone, for the Start
# button a Min Players of 2 shows once the guest is seated, then press it.
#
# The game node's session signals: the driver checks that its signal list has
# all five, connects to them from this script, and checks at the end that
# they agree with the probes: this window's seat, exactly one start, and, on
# the host, the guest's arrival. PRESS_JOIN=1 presses the scene's own
# JoinButton, which the scene connects to the game node's on_join, and checks
# that the scene's `started` connection hid it once play began.
#
# The roster: on `seated` the driver reads the game node's generated roster()
# and finds this window's seat in it, and once both squares are up both
# players, each with a name, this window's seat marked `me` and player 1, the
# host, marked `host` on both windows.
#
# The method list the editor's Connect dialog offers: the lobby methods and
# roster(), without the transport forwards and test probes, which stay
# callable.

const PLAYING := 3 # kboot.Boot_Phase.Playing
const TIMEOUT_MS := 30000
const SIGNALS := ["seated", "player_joined", "player_left", "started", "phase_changed"]
# The Session group's Role and Profile rows list launch.Role's and
# kboot.Network_Profile's members, labelled as Godot labels a GDScript enum's.
const ROLE_MEMBERS := ["Lobby", "Solo", "Host", "Join", "Watch", "Serve"]
const PROFILE_MEMBERS := ["Friends_Coop", "Listen_Server_Action", "Dedicated_Competitive"]
const LISTED_METHODS := ["on_host", "on_join", "on_start", "on_chat", "roster"]
const UNLISTED_METHODS := ["on_packet", "on_peer_left", "on_net_up", "on_net_down", "probe_phase", "probe_me",
	"probe_room_code", "probe_player_count", "probe_my_player", "probe_player_x", "probe_player_y", "probe_player_pid"]

var game: Node = null
var role := ""
var phase := "boot"
var t0 := 0
var start_x := -1.0
var walking := false
var frames_checked := 0
var said := {}
var expect_title := "HELLO, MULTIPLAYER"
var expect_min_players := 1
var press_start := false
var start_pressed := false
var press_join := false

# What the game node's session signals reported.
var heard_seated := -1
var heard_joined: Array[int] = []
var heard_started := 0
var heard_phases: Array[int] = []
var roster_at_seated: Array = []
var roster_at_play: Array = []

func env_or(key: String, fallback: String) -> String:
	var value := OS.get_environment(key)
	return fallback if value == "" else value

func _initialize() -> void:
	role = OS.get_environment("ROLE")
	if role == "": role = "host"
	expect_title = env_or("EXPECT_TITLE", expect_title)
	expect_min_players = int(env_or("EXPECT_MIN_PLAYERS", str(expect_min_players)))
	press_start = OS.get_environment("PRESS_START") == "1"
	press_join = OS.get_environment("PRESS_JOIN") == "1"
	var scene: PackedScene = load(env_or("SCENE", "res://hello.tscn"))
	game = scene.instantiate()
	if not settings_listed():
		print(role.to_upper(), "_FAIL: the Session group is not listed as the Inspector shows it")
		for p in game.get_property_list():
			if str(p.name).begins_with("session") or p.name in ["Session", "Scenes"]:
				print("  ", p)
		game.free()
		game = null
		quit(1)
		return
	print("HELLO_SETTINGS_INSPECTOR_OK")
	if not methods_listed():
		print(role.to_upper(), "_FAIL: the script's method list is not the one the Connect dialog should offer")
		for m in game.get_script().get_script_method_list():
			print("  ", m.name)
		game.free()
		game = null
		quit(1)
		return
	print("HELLO_METHODS_LISTED_OK")
	if not signals_listed():
		print(role.to_upper(), "_FAIL: the game node does not list the five session signals")
		game.free()
		game = null
		quit(1)
		return
	# Connected before the scene enters the tree, as a scene's own connections
	# are. The game node emits them only from its network frame.
	game.connect("seated", on_seated)
	game.connect("player_joined", func(id: int) -> void: heard_joined.append(id))
	game.connect("started", func() -> void: heard_started += 1)
	game.connect("phase_changed", func(p: int) -> void: heard_phases.append(p))
	get_root().add_child(game)
	t0 = Time.get_ticks_msec()
	print(role.to_upper(), "_BOOT")

# `seated` fires once the session holds this window's seat, so the roster
# read here already lists it.
func on_seated(me: int) -> void:
	heard_seated = me
	roster_at_seated = game.roster()

# The Session group in the property list the Inspector reads: a group header
# whose hint string is the prefix the Inspector strips from its rows (so
# `session_title` reads "Title"), the settings in order, then a "Scenes"
# subheader with the same prefix over the three scene slots. The values are
# the ones the scene file saves.
func settings_listed() -> bool:
	var props: Array = game.get_property_list()
	var at := -1
	for i in props.size():
		if props[i].usage & PROPERTY_USAGE_GROUP and props[i].name == "Session":
			at = i
			break
	if at < 0 or props[at].hint_string != "session_":
		return false
	var rows := ["role", "port", "address", "title", "status", "legend", "min_players", "host_migration", "signaling",
		"profile", "tick_rate", "max_fps", "keep_vsync", "", "lobby_scene", "chat_scene", "score_scene"]
	if at + rows.size() >= props.size():
		return false
	for k in rows.size():
		var p: Dictionary = props[at + 1 + k]
		if rows[k] == "":
			if not (p.usage & PROPERTY_USAGE_SUBGROUP and p.name == "Scenes" and p.hint_string == "session_"):
				return false
		elif p.name != "session_" + rows[k]:
			return false
	if not (enum_listed(props, "session_role", ROLE_MEMBERS) and enum_listed(props, "session_profile", PROFILE_MEMBERS)):
		return false
	return game.session_title == expect_title and game.session_min_players == expect_min_players

# An enum row: an Int with an Enum hint whose labels are the members' names
# as String.capitalize() shows them.
func enum_listed(props: Array, row: String, members: Array) -> bool:
	var labels := []
	for m in members:
		labels.append(String(m).capitalize())
	for p in props:
		if p.name == row:
			return p.type == TYPE_INT and p.hint == PROPERTY_HINT_ENUM and p.hint_string == ",".join(labels)
	return false

# The script's method list, which the editor's method pickers (the Connect
# dialog's among them) offer: the lobby methods and roster() are in it; the
# transport forwards and test probes are not, though the node still has them.
func methods_listed() -> bool:
	var names := []
	for m in game.get_script().get_script_method_list():
		names.append(m.name)
	for name in LISTED_METHODS:
		if not name in names:
			return false
	for name in UNLISTED_METHODS:
		if name in names or not game.has_method(name):
			return false
	return true

# The five session signals, as the editor's Node dock lists them.
func signals_listed() -> bool:
	var names := []
	for s in game.get_signal_list():
		names.append(s.name)
	for name in SIGNALS:
		if not name in names:
			return false
	return true

# What the signals reported against what the probes read: this window's
# seat, exactly one start, and, on the host, the guest's arrival (the guest
# is player 2). phase_changed reports the phase once per frame, so a phase
# passed through within one frame is not reported (a host whose role starts
# the game at once goes from Menu to Playing in its first frame); the phases
# it does report only rise, and the last one is Playing.
func signals_agree() -> bool:
	var n := heard_phases.size()
	if heard_seated != game.probe_me() or heard_started != 1 or n == 0 or heard_phases[n - 1] != PLAYING:
		return false
	for i in range(1, n):
		if heard_phases[i] <= heard_phases[i - 1]:
			return false
	return role != "host" or 2 in heard_joined

# The roster read when `seated` fired holds this window's seat, and the one
# read once both squares were up holds both players: each with a name and
# connected, this window's seat alone marked `me`, and player 1, the host,
# alone marked `host`. (By the end the other window may have quit, which the
# roster reports as a disconnected seat.)
func roster_agrees() -> bool:
	var me: int = game.probe_me()
	var seated_row := false
	for p in roster_at_seated:
		if p.id == me:
			seated_row = p.me and p.connected and p.host == (me == 1)
	if not seated_row:
		return false
	if roster_at_play.size() != 2:
		return false
	for p in roster_at_play:
		if not (p.id in [1, 2] and p.name != "" and p.connected and not p.spectator):
			return false
		if p.me != (p.id == me) or p.host != (p.id == 1):
			return false
	return true

# The stock lobby: BootUi/Lobby holds one column whose first child is the
# title label and whose Start button appears once Min Players are seated.
func lobby_column() -> Node:
	return game.get_node("BootUi/Lobby").get_child(0)

func start_button() -> Button:
	for child in lobby_column().get_children():
		if child is Button and child.text == "Start":
			return child
	return null

# Print `line` the first time `key` is reported.
func once(key: String, line: String) -> void:
	if not said.has(key):
		said[key] = true
		print(line)

# Print the session milestones (seated, started, room code), which the game
# itself does not print.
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
	if game == null:
		return true
	var now := Time.get_ticks_msec()
	if now - t0 > TIMEOUT_MS:
		print(role.to_upper(), "_FAIL: timeout in phase ", phase)
		quit(1); return true
	report_session()
	if not said.has("title"):
		if lobby_column().get_child(0).text != expect_title:
			print(role.to_upper(), "_FAIL: the lobby title is not the scene's")
			quit(1); return true
		once("title", "HELLO_SETTINGS_TITLE_OK")
	if press_join and not said.has("join"):
		# The scene's own button, connected in the scene file to the game
		# node's on_join: pressing it is the whole join.
		once("join", "HELLO_SCENE_JOIN_PRESSED")
		game.get_node("JoinButton").emit_signal("pressed")
	if press_start and role == "host" and phase == "boot" and not start_pressed:
		# Min Players is 2: alone, the host waits in the lobby; with the guest
		# seated, the Start button appears and pressing it starts the game.
		if game.probe_phase() == PLAYING:
			print("HOST_FAIL: the game started before Min Players were seated")
			quit(1); return true
		if game.probe_me() != 0 and not start_button().visible:
			once("waiting", "HELLO_START_WAITING")
		elif said.has("waiting") and start_button().visible:
			print("HELLO_START_PRESSED")
			start_pressed = true
			start_button().emit_signal("pressed")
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
				if press_join:
					# The scene connects the game node's `started` to the
					# button's hide.
					if game.get_node("JoinButton").visible:
						print(role.to_upper(), "_FAIL: the scene's started connection did not hide its button")
						quit(1); return true
					print("HELLO_SCENE_WIRING_OK")
				print("HELLO_TWO_UP me=", game.probe_my_player())
				roster_at_play = game.roster()
				phase = "watch"; t0 = now
		"watch":
			if role == "host":
				if not walking and now - t0 > 1000:
					# A second after both squares are up, so the guest has seen
					# them at their spawn points: walk right; the guest watches.
					Input.action_press("move_right")
					walking = true; t0 = now
				elif walking and now - t0 > 3000:
					Input.action_release("move_right")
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
			var heard := "seated=%d joined=%s started=%d phases=%s" % [heard_seated, heard_joined, heard_started, heard_phases]
			if not signals_agree():
				print(role.to_upper(), "_FAIL: the session signals disagree with the probes: ", heard)
				quit(1); return true
			print("HELLO_SIGNALS_OK ", heard)
			if not roster_agrees():
				print(role.to_upper(), "_FAIL: the roster disagrees with the probes: at seated ", roster_at_seated, ", in play ", roster_at_play)
				quit(1); return true
			print("HELLO_ROSTER_OK ", roster_at_play)
			print(role.to_upper(), "_DONE")
			quit(0); return true
	return false
