extends SceneTree

# Driver for session_placement.sh: hello_net with its network stack on a node
# of its own. PLACEMENT is `child` (the Session node is a child of the level,
# hello.tscn) or `autoload` (it is /root/Session, from session.tscn). ROLE
# names this window (host or guest); HELLO_ROLE tells the game which session
# role to take. The driver reads the session through the Session node's
# generated test probes and listens to its `started` signal.
#
# Once both squares are up at their spawn points, under the Session node's
# World, the guest walks left through the level's script and the host
# watches the walk arrive. With the autoload, the guest first changes scene to
# a fresh copy of the level (SceneTree.change_scene_to_file): the old level is
# freed, and the new one finds the same session, with the same seat, still
# playing, both squares still there; the walk then goes through the new
# level, which proves the connection carried on.

const PLAYING := 3 # kboot.Boot_Phase.Playing
const TIMEOUT_MS := 30000
const SPAWNS := [Vector2(160, 120), Vector2(480, 240)] # Spawn1 and Spawn2

var role := ""
var placement := ""
var session: Node = null
var phase := "boot"
var t0 := 0
var me := 0
var level_id := 0
var start_x := -1.0
var hosting := false
var heard_started := 0

func fail(why: String) -> bool:
	print(role.to_upper(), "_FAIL: ", why)
	quit(1)
	return true

func _initialize() -> void:
	role = OS.get_environment("ROLE")
	placement = OS.get_environment("PLACEMENT")
	var level: Node = load("res://hello.tscn").instantiate()
	get_root().add_child(level)
	current_scene = level
	t0 = Time.get_ticks_msec()
	print(role.to_upper(), "_BOOT")

# The Session node: the level's child, or the autoload under /root. Found on
# the first frame, before any network frame has run, so no signal is missed.
func find_session() -> Node:
	var child: Node = current_scene.get_node_or_null("Session")
	var autoload: Node = get_root().get_node_or_null("Session")
	if placement == "child":
		return child if autoload == null else null
	return autoload if child == null else null

func _process(_delta: float) -> bool:
	var now := Time.get_ticks_msec()
	if now - t0 > TIMEOUT_MS:
		return fail("timeout in phase " + phase)
	if session == null:
		session = find_session()
		if session == null:
			return fail("no Session node where the %s placement puts it" % placement)
		session.connect("started", func() -> void: heard_started += 1)
	match phase:
		"boot":
			if role == "host" and session.probe_phase() == PLAYING and not hosting:
				print("PLACEMENT_HOSTING")
				hosting = true
			if session.probe_player_count() == 2 and session.probe_phase() == PLAYING:
				me = session.probe_me()
				print("PLACEMENT_TWO_UP me=%d" % me)
				for i in SPAWNS.size():
					var at := Vector2(session.probe_player_x(i + 1), session.probe_player_y(i + 1))
					if at.distance_to(SPAWNS[i]) > 0.01:
						return fail("square %d did not start at its spawn point" % (i + 1))
				if session.get_node("World").get_child_count() != 2:
					return fail("the squares are not under the Session node's World")
				print("PLACEMENT_SPAWNS_OK")
				t0 = now
				if role == "host":
					start_x = session.probe_player_x(2)
					phase = "watch"
				elif placement == "autoload":
					level_id = current_scene.get_instance_id()
					change_scene_to_file("res://hello.tscn")
					phase = "changing"
				else:
					Input.action_press("move_left")
					phase = "walk"
		"changing":
			if current_scene == null or current_scene.get_instance_id() == level_id:
				return false
			if instance_from_id(level_id) != null:
				return fail("the old level was not freed")
			if get_root().get_node("Session") != session:
				return fail("the Session node did not survive the scene change")
			if session.probe_me() != me or session.probe_phase() != PLAYING or session.probe_player_count() != 2:
				return fail("the session did not carry on across the scene change")
			print("PLACEMENT_SCENE_CHANGED_OK me=%d" % me)
			# The new level's script moves this window's square through the
			# same session.
			Input.action_press("move_left")
			phase = "walk"; t0 = now
		"walk":
			if now - t0 > 2000:
				Input.action_release("move_left")
				print("PLACEMENT_GUEST_WALKED x=%.0f" % session.probe_player_x(0))
				phase = "linger"; t0 = now
		"linger":
			# Stay connected while the host watches the walk arrive.
			if now - t0 > 3000:
				return done()
		"watch":
			var d: float = start_x - session.probe_player_x(2)
			if d > 60.0:
				print("PLACEMENT_SAW_WALK d=%.0f" % d)
				return done()
	return false

func done() -> bool:
	if heard_started != 1:
		return fail("the Session node's started signal fired %d times" % heard_started)
	print("PLACEMENT_SIGNALS_OK started=1")
	print(role.to_upper(), "_DONE")
	quit(0)
	return true
