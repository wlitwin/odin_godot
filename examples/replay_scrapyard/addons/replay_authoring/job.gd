@tool
extends RefCounted

# Runs one declared authoring action with Godot's own process and file APIs.
# The editor dock, run_action.gd and project tools share it, so every caller
# applies the same build, scene and report rules on every platform. Call
# begin(), then poll() from a frame callback until `done`; `report` then holds
# the final result, which is also written to `result_path`.

const Manifest = preload("manifest.gd")

# Engine failures that make a validation process fail even when its report says ok.
const ENGINE_ERRORS := "(?m)SCRIPT ERROR|^ERROR:|ODIN_SCRIPT_PANIC|leaked at exit|resources still in use"
# Odin compiler errors in build output: the file and its line.
const COMPILE_ERRORS := "(?m)^(.+?\\.odin)\\((\\d+):\\d+\\) Error:"
const BUILD_SECONDS := 180.0

# The Godot executable that runs validation scenes and project workers.
var godot := OS.get_executable_path()
var action: Dictionary = {}
var request: Dictionary = {}
var directory := ""
var result_path := ""
var message := ""
var report: Dictionary = {}
var done := false
# The running child process, or -1 between processes and after the job ends.
var pid := -1

var _logs: Array = []
var _stage: Dictionary = {}
var _cancelled := false


# Starts the action that `raw` names, for example {"action": "validate"}. The
# manifest is read again so a job always follows the file on disk. Invalid
# requests and missing tools end the job at once with a failed report.
func begin(raw: Variant, result: String = "") -> void:
	var loaded := Manifest.load_manifest()
	var checked := Manifest.normalize_request(loaded.manifest, raw) if loaded.ok else loaded
	if result.is_empty():
		var id: String = checked.request.action if checked.ok else "request"
		result = ProjectSettings.globalize_path("res://.godot/replay_authoring/jobs").path_join("%s-%d" % [id, int(Time.get_unix_time_from_system() * 1000000.0)]).path_join("result.json")
	result_path = result
	directory = result.get_base_dir()
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		_finish(_failure("$job", "Cannot create the authoring job directory " + directory + "."))
		return
	if not checked.ok:
		_finish(checked)
		return
	action = checked.action
	request = checked.request
	if not _write(directory.path_join("request.json"), JSON.stringify(request, "  ") + "\n"):
		_finish(_failure("$job", "Cannot save the authoring request."))
		return
	match action.kind:
		"run_scene":
			_build()
		"worker":
			_worker(loaded.manifest)
		_:
			_finish(_failure("$request.action", "Open-scene actions run in the editor."))


# Advances the job without blocking. Returns true while it is still running.
func poll() -> bool:
	if done or _stage.is_empty():
		return not done
	_drain()
	if action.kind == "worker":
		var published := _read_json(result_path)
		if published.get("running", false):
			message = str(published.get("message", message))
	var seconds: float = _stage.timeout
	if seconds > 0 and Time.get_ticks_msec() - _stage.started > seconds * 1000.0:
		var label: String = _stage.label
		var log_path: String = _stage.log_path
		_stop()
		_finish(_failure("$" + label, "%s exceeded %d seconds; see %s." % [label.capitalize(), int(seconds), log_path.get_file()]))
		return false
	if OS.is_process_running(_stage.pid):
		return true
	_drain()
	var code := OS.get_process_exit_code(_stage.pid)
	var finished: Callable = _stage.finished
	var output := _close()
	finished.call(code, output)
	return not done


# Stops the job. A build or validation process is ended at once; a project
# worker receives the cancellation file that replay/editor/jobs.py watches.
func cancel() -> void:
	if done or _cancelled:
		return
	_cancelled = true
	if action.get("kind") == "worker":
		_write(result_path.get_basename() + ".cancel", "cancel")
		message = "Cancelling…"
		return
	_stop()
	_finish(_failure("$job", "Cancelled."))


# Checks the shape every authoring report shares. Returns "" when it is valid.
static func check_report(value: Variant) -> String:
	if not (value is Dictionary and value.get("ok") is bool and value.get("issues") is Array):
		return "Authoring reports require an ok boolean and an issues array."
	for issue: Variant in value.issues:
		if not (issue is Dictionary and ["source", "path", "message"].all(func(key: String) -> bool: return issue.get(key) is String)):
			return "Each issue needs source, path and message strings."
	for key in ["message", "details", "navigate_to"]:
		if value.has(key) and not value[key] is String:
			return "Report %s must be text." % key
	if value.has("outputs") and not (value.outputs is Array and value.outputs.all(func(output: Variant) -> bool: return output is Dictionary and output.get("path") is String and output.get("label") is String)):
		return "Report outputs require label and path strings."
	return ""


# Turns a finished validation process into its report. A missing or malformed
# report, a nonzero exit status or an engine error never counts as success.
static func scene_report(scene: String, code: int, output: String, report_file: String) -> Dictionary:
	if not FileAccess.file_exists(report_file):
		return {"ok": false, "message": scene + " stopped without a structured report; see the validation log.", "issues": [{"source": scene, "path": "$process", "message": _tail(output, 4000)}]}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(report_file)) != OK:
		return {"ok": false, "message": scene + " wrote a report that is not JSON: " + json.get_error_message(), "issues": [{"source": scene, "path": "$report", "message": json.get_error_message()}]}
	var problem := check_report(json.data)
	if not problem.is_empty():
		return {"ok": false, "message": scene + " wrote an invalid report: " + problem, "issues": [{"source": scene, "path": "$report", "message": problem}]}
	var result: Dictionary = json.data.duplicate(true)
	if code != 0 or RegEx.create_from_string(ENGINE_ERRORS).search(output) != null:
		result.ok = false
		if not result.has("message"):
			result.message = "Validation process failed; see the validation log."
		if result.issues.is_empty():
			result.issues = [{"source": scene, "path": "$process", "message": _tail(output, 4000)}]
	return result


# Lists Odin compiler errors in project files as clickable issues.
static func compile_issues(output: String) -> Array:
	var project := ProjectSettings.globalize_path("res://")
	var found: Array = []
	for match in RegEx.create_from_string(COMPILE_ERRORS).search_all(output):
		var file := match.get_string(1).strip_edges().replace("\\", "/")
		if file.begins_with(project):
			found.append({"source": "res://" + file.trim_prefix(project), "path": "$compile", "line": int(match.get_string(2)), "message": "Odin compilation failed; see the build log."})
	return found


# The odin_godot directory this project builds against, found the same way the
# Odin editor integration finds it: the odin_godot/root project setting, the
# ODIN_GODOT_ROOT environment variable, an installed res://addons/odin_godot,
# then the directory the last successful build recorded.
static func framework_root() -> String:
	var setting := str(ProjectSettings.get_setting("odin_godot/root", ""))
	if not setting.is_empty():
		return setting
	var environment := OS.get_environment("ODIN_GODOT_ROOT")
	if not environment.is_empty():
		return environment
	for candidate in [ProjectSettings.globalize_path("res://addons/odin_godot"), _remembered("root")]:
		if not candidate.is_empty() and DirAccess.dir_exists_absolute(candidate.path_join("godot")):
			return candidate
	return ""


# The Python interpreter for project workers: ODIN_GODOT_PYTHON, the interpreter
# the last build recorded, then python3 or python on PATH. "" when none exists.
static func python_executable() -> String:
	var chosen := OS.get_environment("ODIN_GODOT_PYTHON")
	if not chosen.is_empty():
		return chosen if FileAccess.file_exists(chosen) else _on_path(chosen)
	chosen = _remembered("python3")
	if not chosen.is_empty():
		return chosen
	for name in ["python3", "python"]:
		chosen = _on_path(name)
		if not chosen.is_empty():
			return chosen
	return ""


# Builds with the entry point a developer uses on this platform. It compiles
# the project's scripts and modules; the editor keeps the core it loaded.
static func build_command(framework: String, project: String) -> Dictionary:
	if OS.get_name() == "Windows":
		return {"path": "powershell", "arguments": ["-NoProfile", "-ExecutionPolicy", "Bypass", "-File", framework.path_join("build/build_scripts.ps1"),
			"-Root", framework, "-Project", project, "-SkipCore"], "environment": {}, "script": framework.path_join("build/build_scripts.ps1")}
	return {"path": "bash", "arguments": [framework.path_join("build/build_scripts.sh"), project],
		"environment": {"ODIN_GODOT_ROOT": framework, "SKIP_CORE": "1"}, "script": framework.path_join("build/build_scripts.sh")}


func _build() -> void:
	var framework := framework_root()
	if framework.is_empty():
		_finish(_failure("$build", "Cannot find odin_godot. Set the odin_godot/root project setting or ODIN_GODOT_ROOT, or build the project once from your toolchain shell."))
		return
	var command := build_command(framework, _project())
	if not FileAccess.file_exists(command.script):
		_finish(_failure("$build", "The build entry point " + command.script + " does not exist. Check odin_godot/root or ODIN_GODOT_ROOT."))
		return
	message = "Building current Odin scripts…"
	_spawn("build", command.path, command.arguments, command.environment, BUILD_SECONDS, _built)


func _built(code: int, output: String) -> void:
	if code == 0:
		_scene()
		return
	var issues := compile_issues(output)
	if issues.is_empty():
		issues = [{"source": Manifest.PATH, "path": "$build", "message": _tail(output, 10000)}]
	_finish({"ok": false, "message": "Building the Odin scripts failed; see the build log.", "issues": issues})


func _scene() -> void:
	var scene: String = action.scene
	var report_file := directory.path_join("validation.json")
	if FileAccess.file_exists(report_file):
		DirAccess.remove_absolute(report_file)
	var request_file := directory.path_join("scene-request.json")
	if not _write(request_file, JSON.stringify(request, "  ") + "\n"):
		_finish(_failure("$job", "Cannot save the scene request."))
		return
	message = "Running " + scene + "…"
	_spawn("validation", godot, ["--headless", "--path", _project(), scene],
		{"REPLAY_AUTHORING_REPORT": report_file, "REPLAY_AUTHORING_REQUEST": request_file}, float(action.timeout), _scene_finished.bind(report_file))


func _scene_finished(code: int, output: String, report_file: String) -> void:
	_finish(scene_report(action.scene, code, output, report_file))


func _worker(manifest: Dictionary) -> void:
	var framework := framework_root()
	var runner := framework.path_join("replay/editor/worker.py")
	if framework.is_empty() or not FileAccess.file_exists(runner):
		_finish(_failure("$worker", "Cannot find odin_godot's replay/editor/worker.py. Set the odin_godot/root project setting or ODIN_GODOT_ROOT, or build the project once from your toolchain shell."))
		return
	var python := python_executable()
	if python.is_empty():
		_finish(_failure("$worker", "This action runs the project's Python worker " + manifest.worker + ", and no Python 3 was found. Install Python 3, set ODIN_GODOT_PYTHON, or build the project once from a shell where python3 is available."))
		return
	message = "Starting " + action.id + "…"
	_spawn("worker", python, [runner, "--project", _project(), "--framework", framework, "--godot", godot,
		"--result", result_path, "--request", directory.path_join("request.json")], {}, 0.0, _worker_finished.bind(manifest.worker))


func _worker_finished(code: int, output: String, worker: String) -> void:
	var published := _read_json(result_path)
	if published.is_empty() or published.get("running", false):
		_finish({"ok": false, "message": "The project worker stopped without a completed report; see its output log.", "issues": [{"source": worker, "path": "$process", "message": _tail(output, 4000)}]})
		return
	var problem := check_report(published)
	if not problem.is_empty():
		_finish({"ok": false, "message": "The project worker wrote an invalid report: " + problem, "issues": [{"source": worker, "path": "$report", "message": problem}]})
		return
	if code != 0 and published.ok:
		published.ok = false
		published.message = "The project worker exited with status %d; see its output log." % code
	_finish(published)


# Starts one bounded child process whose combined output goes to a log file.
# Children inherit this process's environment, so the job's own variables are
# set only around the start and restored at once.
func _spawn(label: String, path: String, arguments: Array, environment: Dictionary, timeout: float, finished: Callable) -> void:
	var log_path := directory.path_join(label + "-output.log" if label == "worker" else "%02d-%s.log" % [_logs.size(), label])
	_logs.append(log_path)
	var log := FileAccess.open(log_path, FileAccess.WRITE)
	if log == null:
		_finish(_failure("$job", "Cannot write the " + label + " log."))
		return
	log.store_line("$ " + " ".join(PackedStringArray([path] + arguments)))
	var previous := {}
	for name: String in environment:
		previous[name] = [OS.get_environment(name)] if OS.has_environment(name) else []
		OS.set_environment(name, environment[name])
	var process := OS.execute_with_pipe(path, PackedStringArray(arguments), false)
	for name: String in previous:
		if previous[name].is_empty():
			OS.unset_environment(name)
		else:
			OS.set_environment(name, previous[name][0])
	if process.is_empty():
		log.close()
		_finish(_failure("$" + label, "Could not start " + path + "."))
		return
	pid = process.pid
	_stage = {"label": label, "pid": process.pid, "stdio": process.stdio, "stderr": process.stderr, "log": log, "log_path": log_path,
		"output": PackedByteArray(), "started": Time.get_ticks_msec(), "timeout": timeout, "finished": finished}


func _drain() -> void:
	for pipe: FileAccess in [_stage.stdio, _stage.stderr]:
		while true:
			var chunk := pipe.get_buffer(65536)
			if chunk.is_empty():
				break
			_stage.log.store_buffer(chunk)
			_stage.output.append_array(chunk)


func _close() -> String:
	var output: String = _stage.output.get_string_from_utf8()
	_stage.stdio.close()
	_stage.stderr.close()
	_stage.log.close()
	_stage = {}
	pid = -1
	return output


# Ends the running process. Godot reaps it, so it is not queried again.
func _stop() -> void:
	if _stage.is_empty():
		return
	_drain()
	OS.kill(_stage.pid)
	_close()


func _finish(result: Dictionary) -> void:
	report = result.duplicate(true)
	report.running = false
	if not report.has("message"):
		report.message = "Completed." if report.get("ok", false) else "Validation failed."
	var logs: Array = report.get("logs", []).duplicate()
	for path in _logs:
		if not path in logs:
			logs.append(path)
	report.logs = logs
	if not result_path.is_empty() and DirAccess.dir_exists_absolute(directory):
		var pending := result_path.get_basename() + ".pending"
		if not _write(pending, JSON.stringify(report, "  ") + "\n") or DirAccess.rename_absolute(pending, result_path) != OK:
			report.ok = false
			report.issues.append({"source": Manifest.PATH, "path": "$job", "message": "Cannot write the authoring report " + result_path + "."})
	message = report.message
	done = true


func _failure(path: String, text: String) -> Dictionary:
	return {"ok": false, "message": text, "issues": [{"source": Manifest.PATH, "path": path, "message": text}]}


func _project() -> String:
	return ProjectSettings.globalize_path("res://").trim_suffix("/")


static func _tail(text: String, length: int) -> String:
	return text.substr(maxi(0, text.length() - length))


static func _write(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text)
	file.close()
	return true


static func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		return {}
	return json.data if json.data is Dictionary else {}


static func _remembered(key: String) -> String:
	var path := ProjectSettings.globalize_path("res://.godot/odin_godot/toolchain").path_join(key)
	if not FileAccess.file_exists(path):
		return ""
	var value := FileAccess.get_file_as_string(path).trim_suffix("\n").trim_suffix("\r")
	return value if not value.is_empty() and (FileAccess.file_exists(value) or DirAccess.dir_exists_absolute(value)) else ""


static func _on_path(name: String) -> String:
	var windows := OS.get_name() == "Windows"
	var names := [name, name + ".exe"] if windows else [name]
	for folder in OS.get_environment("PATH").split(";" if windows else ":", false):
		for candidate: String in names:
			if FileAccess.file_exists(folder.path_join(candidate)):
				return folder.path_join(candidate)
	return ""
