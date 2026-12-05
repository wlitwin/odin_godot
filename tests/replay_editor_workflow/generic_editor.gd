@tool
extends EditorPlugin

func _enter_tree() -> void:
	if OS.get_environment("GENERIC_AUTHORING_CHECK") == "1": run.call_deferred()

func find_plugin(node: Node) -> Node:
	if node.get_script() != null and node.get_script().resource_path == "res://addons/replay_authoring/plugin.gd": return node
	for child in node.get_children():
		var found := find_plugin(child)
		if found != null: return found
	return null

func wait_job(plugin: Node) -> Dictionary:
	await get_tree().process_frame
	var deadline := Time.get_ticks_msec() + 120000
	while (plugin.busy() or not plugin.pending_request.is_empty()) and Time.get_ticks_msec() < deadline:
		await get_tree().create_timer(.05).timeout
	assert(not plugin.busy() and plugin.pending_request.is_empty(), "generic authoring deadline")
	return plugin.last_report

func job_count() -> int:
	return DirAccess.get_directories_at("res://.godot/replay_authoring/jobs").size() if DirAccess.dir_exists_absolute("res://.godot/replay_authoring/jobs") else 0

# The first line of a job log is the command the dock started.
func command(log_path: String) -> String:
	return FileAccess.get_file_as_string(log_path).get_slice("\n", 0)

func run() -> void:
	await get_tree().create_timer(1).timeout
	var plugin := find_plugin(get_tree().root)
	assert(plugin != null)
	assert(not plugin.busy() and plugin.last_report.ok, "declared actions load without a job")
	assert(plugin.buttons.keys() == ["check-orbit", "preview-orbit", "stall-briefly", "stall"])
	assert(plugin.controls.is_empty() and not plugin.config.has("status_action"))
	var before := job_count()
	await get_tree().create_timer(6).timeout
	assert(not plugin.busy() and job_count() == before, "no undeclared status polling")
	plugin._start("validate")
	assert(not plugin.last_report.ok and job_count() == before, "undeclared action never launches")
	var resource: Resource = load("res://orbit.tres")
	get_editor_interface().edit_resource(resource)
	resource.radius = -1
	get_editor_interface().set_object_edited(resource, true)
	plugin._start("check-orbit")
	var invalid := await wait_job(plugin)
	assert(not invalid.ok and invalid.issues[0].source == "res://orbit.tres" and invalid.issues[0].path == "radius", str(invalid))
	plugin._open_issue(0)
	assert(get_editor_interface().get_inspector().get_edited_object() == resource)
	resource.radius = 7
	get_editor_interface().set_object_edited(resource, true)
	# Let the dock's once-a-second poll notice the unsaved edit, then hold the poll
	# back until the job has finished: the first poll after a job is the one that
	# must not mistake the action's own save for newly saved changes.
	await get_tree().create_timer(1.2).timeout
	assert("unsaved" in plugin.status.text)
	plugin.edits_clock = -600.0
	plugin._start("check-orbit")
	var valid := await wait_job(plugin)
	assert(valid.ok and not valid.has("stale"), str(valid))
	assert(plugin.status.text == "Validation passed", "validation alone does not claim baked content is current")
	plugin.edits_clock = 2.0
	for _frame in 3: await get_tree().process_frame
	assert(plugin.status.text == "Validation passed", "the poll after an action keeps its result")
	# The dock built with the platform's build entry point and ran the scene with
	# this Godot executable. Neither command is Python.
	assert(valid.logs.size() == 2, str(valid.logs))
	var build: String = command(valid.logs[0])
	var scene: String = command(valid.logs[1])
	assert(build.begins_with("$ bash ") and build.contains("build/build_scripts.sh"), build)
	assert(scene.begins_with("$ " + OS.get_executable_path() + " --headless") and scene.ends_with("res://validate.tscn"), scene)
	assert(not build.to_lower().contains("python") and not scene.to_lower().contains("python"))
	assert(FileAccess.file_exists(plugin.result_path) and JSON.parse_string(FileAccess.get_file_as_string(plugin.result_path)).ok, "the report is kept with the job")
	before = job_count()
	plugin._start("preview-orbit")
	for _frame in 5: await get_tree().process_frame
	assert(get_editor_interface().get_edited_scene_root().scene_file_path == "res://preview.tscn")
	assert(not plugin.busy() and job_count() == before, "opening a preview runs no job")
	# A validation scene that outlives its timeout fails and is stopped.
	plugin._start("stall-briefly")
	var stalled := await wait_job(plugin)
	assert(not stalled.ok and "exceeded 2 seconds" in stalled.message, str(stalled))
	# Cancelling ends the running validation process and reports failure.
	plugin._start("stall")
	var deadline := Time.get_ticks_msec() + 60000
	# The dock holds a request while the project rescans after the previous
	# job, and result_path names that previous job until this one starts: wait
	# for the job to start, then for its own scene to record its process.
	while (not plugin.busy() or not FileAccess.file_exists(plugin.result_path.get_base_dir().path_join("stall.pid"))) and Time.get_ticks_msec() < deadline:
		await get_tree().create_timer(.05).timeout
	assert(plugin.busy(), "the stalled scene is still running")
	plugin._cancel()
	var cancelled := await wait_job(plugin)
	assert(not cancelled.ok and cancelled.message == "Cancelled.", str(cancelled))
	resource.radius = 8
	get_editor_interface().set_object_edited(resource, true)
	await get_tree().create_timer(1.2).timeout
	assert("unsaved" in plugin.status.text)
	before = job_count()
	await get_tree().create_timer(1).timeout
	assert(job_count() == before)
	plugin._start("check-orbit")
	assert((await wait_job(plugin)).ok)
	print("REPLAY_GENERIC_AUTHORING_OK actions=true no_status=true built_in=true no_python=true saved_toolchain=true preview=true timeout=true cancel=true")
	get_tree().quit()
