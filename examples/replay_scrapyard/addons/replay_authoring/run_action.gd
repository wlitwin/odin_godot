extends SceneTree

# Runs one declared authoring action without the editor, for scripts and CI:
#
#   godot --headless --path . --script res://addons/replay_authoring/run_action.gd -- --action validate
#
# --request FILE runs an action with inputs, for example
# {"action": "validate", "inputs": {"definition": "res://data/item.tres"}}.
# --result FILE chooses where the report is written (a relative path is inside
# the project), and --godot PATH runs validation scenes and project workers
# with another Godot executable. The report path is printed, and the exit
# status is 0 only when the report is ok.

const Job = preload("job.gd")
const USAGE := "Usage: godot --headless --path PROJECT --script res://addons/replay_authoring/run_action.gd -- (--action ID | --request FILE) [--result FILE] [--godot PATH]"

var job: Job


func _initialize() -> void:
	var options := {}
	var arguments := OS.get_cmdline_user_args()
	var index := 0
	while index < arguments.size():
		var name := arguments[index]
		if not name in ["--action", "--request", "--result", "--godot"] or index + 1 >= arguments.size():
			_stop(USAGE)
			return
		options[name] = arguments[index + 1]
		index += 2
	if options.has("--action") == options.has("--request"):
		_stop(USAGE)
		return
	var request: Variant = {"action": options.get("--action")}
	if options.has("--request"):
		var json := JSON.new()
		if json.parse(FileAccess.get_file_as_string(options["--request"])) != OK:
			_stop("Cannot read the request " + options["--request"] + ".")
			return
		request = json.data
	var result: String = options.get("--result", "")
	if not result.is_empty() and not result.is_absolute_path():
		result = ProjectSettings.globalize_path("res://").path_join(result)
	job = Job.new()
	if options.has("--godot"):
		job.godot = options["--godot"]
	job.begin(request, result)


func _process(_delta: float) -> bool:
	if job == null:
		return false
	if job.poll():
		OS.delay_msec(50)
		return false
	print(str(job.report.message) + " Report: " + job.result_path)
	quit(0 if job.report.get("ok", false) else 1)
	job = null
	return false


func _stop(text: String) -> void:
	printerr(text)
	quit(2)
