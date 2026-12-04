@tool
extends SceneTree

# The methods the editor's Connect dialog offers for a Kit game node, read the
# way the dialog reads them. In the editor the game node's script runs as a
# placeholder, and the dialog lists the placeholder's method list, which is the
# script's method list. The lobby methods and roster() are in it; the transport
# forwards and the generated test probes are not, though the node still has
# them, because the transport and the test driver call them by name.
#
# Run in the editor, with SCENE naming the game's scene (examples/hello_net/run.sh):
#   SCENE=res://hello.tscn $GODOT --headless --editor --path examples/hello_net \
#       --script tests/kitboot/editor_methods.gd
# Prints EDITOR_METHODS_OK.

const LISTED := ["on_host", "on_join", "on_start", "on_chat", "roster"]
const UNLISTED := ["on_packet", "on_peer_left", "on_net_up", "on_net_down", "probe_phase", "probe_me",
	"probe_room_code", "probe_player_count", "probe_my_player", "probe_player_x", "probe_player_y", "probe_player_pid"]

func _initialize() -> void:
	if not Engine.is_editor_hint():
		print("EDITOR_METHODS_FAIL: not running in the editor")
		quit(1)
		return
	var game: Node = (load(OS.get_environment("SCENE")) as PackedScene).instantiate()
	var names := []
	for m in game.get_method_list():
		names.append(m.name)
	var problems := []
	for name in LISTED:
		if not name in names:
			problems.append("%s is not offered" % name)
	for name in UNLISTED:
		if name in names:
			problems.append("%s is offered" % name)
		if not game.has_method(name):
			problems.append("the node lost %s" % name)
	game.free()
	if not problems.is_empty():
		print("EDITOR_METHODS_FAIL: ", ", ".join(problems))
		quit(1)
		return
	print("EDITOR_METHODS_OK")
	quit(0)
