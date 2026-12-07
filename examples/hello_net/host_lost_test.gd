extends SceneTree

# Driver for run.sh's "host lost" act, on the game exactly as it is: it has no
# migration hooks and no host_left hook, so what happens here is Kit's own
# doing. ROLE names the window:
#
#   host   hosts; the act kills its process once the guest plays.
#   guest  joins with HELLO_ROLE=join and sees the host disappear. It must end
#          up in the lobby: phase Menu, no squares left, the lobby showing and
#          its status line giving the reason. It then presses Host in that
#          lobby, plays a new game of its own on the same port, and waits for
#          the late window to join it.
#   late   joins the guest's new game.

const MENU := 0 # kboot.Boot_Phase.Menu
const PLAYING := 3 # kboot.Boot_Phase.Playing
const TIMEOUT_MS := 60000
const SETTLE_MS := 2000 # how long the lobby may take to be complete once the phase is Menu
const REASON := "Lost the connection to the host"

var game: Node = null
var role := ""
var t0 := 0
var said := {}
var stage := "joining"
var menu_at := -1
var done_at := -1

func _initialize() -> void:
	role = OS.get_environment("ROLE")
	game = (load("res://hello.tscn") as PackedScene).instantiate()
	get_root().add_child(game)
	t0 = Time.get_ticks_msec()

func say(text: String) -> void:
	if not said.has(text):
		said[text] = true
		print(role.to_upper(), "_", text)

func fail(text: String) -> bool:
	print(role.to_upper(), "_FAIL: ", text)
	quit(1)
	return true

func squares() -> int:
	var count := 0
	var pending: Array[Node] = [game]
	while not pending.is_empty():
		var node: Node = pending.pop_back()
		var script: Script = node.get_script()
		if script != null and script.resource_path.ends_with("player.odin") and not node.is_queued_for_deletion():
			count += 1
		pending.append_array(node.get_children())
	return count

func lobby() -> Control:
	return game.find_child("Lobby", true, false) as Control

func lobby_texts() -> Array[String]:
	var texts: Array[String] = []
	var pending: Array[Node] = [lobby()]
	while not pending.is_empty():
		var node: Node = pending.pop_front()
		if node is Label:
			texts.append((node as Label).text)
		pending.append_array(node.get_children())
	return texts

func host_button_showing() -> bool:
	for node in lobby().find_children("*", "Button", true, false):
		if (node as Button).text == "Host":
			return (node as Button).is_visible_in_tree()
	return false

func _process(_delta: float) -> bool:
	var now := Time.get_ticks_msec() - t0
	if done_at >= 0:
		# Stay a moment so the other window still sees this one.
		if now - done_at >= 1500:
			quit(0)
			return true
		return false
	if now > TIMEOUT_MS:
		return fail("timed out at stage %s; said %s" % [stage, said.keys()])
	var phase := int(game.call("probe_phase"))
	var players := int(game.call("probe_player_count"))
	if phase == PLAYING and int(game.call("probe_my_player")) != 0:
		say("PLAYING")
	match role:
		"host":
			pass # the act kills this process
		"late":
			if phase == PLAYING and players == 2 and squares() == 2:
				say("JOINED")
				done_at = now
		"guest":
			guest(now, phase, players)
	return false

func guest(now: int, phase: int, players: int) -> void:
	match stage:
		"joining":
			if phase == PLAYING and players == 2 and squares() == 2:
				if lobby().is_visible_in_tree():
					fail("the lobby is showing during play")
				say("TWO_SQUARES")
				stage = "watching"
		"watching":
			if phase != MENU:
				return
			if menu_at < 0:
				menu_at = now
			var complete: bool = (squares() == 0 and players == 0 and lobby().is_visible_in_tree()
				and host_button_showing() and lobby_texts().has(REASON))
			if complete:
				say("BACK_IN_THE_MENU")
				game.call("on_host")
				stage = "rehosting"
			elif now - menu_at > SETTLE_MS:
				fail("the phase is Menu but squares=%d players=%d lobby_showing=%s host_button=%s texts=%s" % [
					squares(), players, lobby().is_visible_in_tree(), host_button_showing(), lobby_texts()])
		"rehosting":
			if phase == PLAYING and players == 1 and squares() == 1 and not lobby().is_visible_in_tree():
				say("REHOSTED")
				stage = "waiting"
		"waiting":
			if players == 2 and squares() == 2:
				say("LATE_ARRIVED")
				done_at = now
