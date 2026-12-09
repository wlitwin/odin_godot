extends Node

# Autoload added to a copy of examples/hello_net for the browser check
# (tests/kitboot/web_default_flow.sh). It reports what the game shows, twice a
# second, on the browser console, and walks this window's square to the right
# when the page URL carries ?walk=1. The game itself is unchanged: the probe
# reads it through the generated test probes, which the check keeps in the
# export.

var walking := false
var since := 0.0

func squares() -> Array:
	var places := []
	var pending: Array[Node] = [get_tree().current_scene]
	while not pending.is_empty():
		var node: Node = pending.pop_back()
		if node == null:
			continue
		var script: Script = node.get_script()
		if script != null and script.resource_path.ends_with("player.odin"):
			places.append(int(round((node as Node2D).position.x)))
		pending.append_array(node.get_children())
	places.sort()
	return places

func _process(delta: float) -> void:
	var game := get_tree().current_scene
	if game == null or not game.has_method("probe_phase"):
		return
	var phase := int(game.call("probe_phase"))
	var players := int(game.call("probe_player_count"))
	if phase == 3 and players == 2 and not walking and str(JavaScriptBridge.eval("window.location.search")).contains("walk=1"):
		walking = true
		Input.action_press("move_right")
	since += delta
	if since >= 0.5:
		since = 0.0
		print("HELLO_WEB phase=%d players=%d squares=%s" % [phase, players, str(squares())])
