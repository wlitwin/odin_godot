@tool
extends EditorPlugin

func _enter_tree() -> void: run.call_deferred()

func find_dock(node: Node) -> Node:
	if node.get_script() != null and node.get_script().resource_path == "res://addons/replay_authoring/plugin.gd": return node
	for child in node.get_children():
		var found := find_dock(child)
		if found != null: return found
	return null

func wait_job(plugin: Node) -> Dictionary:
	await get_tree().process_frame
	var deadline := Time.get_ticks_msec() + 180000
	while (plugin.busy() or not plugin.pending_request.is_empty()) and Time.get_ticks_msec() < deadline:
		await get_tree().create_timer(.05).timeout
	assert(not plugin.busy() and plugin.pending_request.is_empty())
	return plugin.last_report

func run() -> void:
	await get_tree().create_timer(1).timeout
	var plugin := find_dock(get_tree().root)
	assert(plugin != null, "The copied starter must include its enabled dock before any build")
	assert(get_editor_interface().is_plugin_enabled("replay_authoring"))
	assert(plugin.buttons.keys() == ["validate", "preview"], "Declared actions load before the first build")
	assert(not plugin.busy() and plugin.last_report.ok)
	# The editor has no compiler on PATH and nothing is recorded yet, so the
	# build entry point explains the setup step and validation does not pass.
	plugin._start("validate")
	var before := await wait_job(plugin)
	assert(not before.ok and "Odin setup:" in str(before.issues), str(before))
	assert(plugin.issues.item_count > 0)
	var marker := FileAccess.open("res://.godot/first-open-ready", FileAccess.WRITE)
	marker.store_string("dock loaded before compilation\n")
	marker.close()
	# The external harness builds once from its toolchain shell while this
	# editor stays open, then leaves a marker.
	var deadline := Time.get_ticks_msec() + 180000
	while not FileAccess.file_exists("res://.godot/first-build-done") and Time.get_ticks_msec() < deadline:
		await get_tree().create_timer(.1).timeout
	assert(FileAccess.file_exists("res://.godot/first-build-done"), "first build deadline")
	plugin._start("validate")
	var after := await wait_job(plugin)
	assert(after.ok, str(after))
	assert(plugin.issues.item_count == 0, "A passing validation clears the setup issue")
	print("REPLAY_FIRST_OPEN_OK dock=true actions_before_build=true recorded_toolchain=true")
	get_tree().quit()
