extends SceneTree

# Loads the SQLite-linked probe script and calls into the library it links.


func _init() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func _run() -> void:
	var node := Node.new()
	node.set_script(load("res://scripts/probe.odin"))
	root.add_child(node)
	var version := 0
	if node.has_method("sqlite_version"):
		version = node.call("sqlite_version")
	node.free()
	if version <= 0:
		push_error("the SQLite-linked script library did not load")
		quit(1)
		return
	print("BOX3D_BUILD_POLICY_LOADED sqlite=%d" % version)
	quit(0)
