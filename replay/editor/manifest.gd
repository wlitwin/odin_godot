@tool
extends RefCounted

# Reads and checks replay_authoring.json, the project's authoring vocabulary,
# and turns a clicked or scripted request into the values an action receives.
# replay/editor/manifest.py applies the same rules for project Python workers;
# tests/replay_editor_workflow/contract_cases.json keeps the two in step.

const PATH := "res://replay_authoring.json"
const INPUT_KINDS := ["resource", "file", "text", "choice"]
const ACTION_KINDS := ["open_scene", "run_scene", "worker"]
const SCENE_SUFFIXES := [".tscn", ".scn"]


# Remembers the first broken rule and reports it the way an action failure is reported.
class Check:
	var path := ""
	var message := ""

	func require(condition: bool, field: String, text: String) -> bool:
		if not condition and message.is_empty():
			path = field
			message = text
		return condition

	func report() -> Dictionary:
		return {"ok": false, "running": false, "message": message, "issues": [{"source": PATH, "path": path, "message": message}]}


# Returns {"ok": true, "manifest": normalized} or a failed report naming the field.
static func load_manifest() -> Dictionary:
	var check := Check.new()
	if not check.require(FileAccess.file_exists(PATH), "$", "Cannot read replay_authoring.json: the file does not exist."):
		return check.report()
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(PATH)) != OK:
		check.require(false, "$", "Cannot read replay_authoring.json: %s (line %d)." % [json.get_error_message(), json.get_error_line()])
		return check.report()
	var value: Variant = json.data
	if not _fields(check, value, ["version", "title", "worker", "inputs", "actions", "status_action"], "$"):
		return check.report()
	if not check.require(_is_integer(value.get("version")) and int(value.version) == 1, "version", "Use authoring manifest version 1."):
		return check.report()
	var result := {"version": 1, "title": value.get("title", "Replay"), "inputs": [], "actions": []}
	if not check.require(_text(result.title), "title", "Provide a nonempty title."):
		return check.report()
	var inputs: Variant = value.get("inputs", [])
	if not check.require(inputs is Array, "inputs", "Expected an array of input declarations."):
		return check.report()
	var input_ids: Array = []
	for index in inputs.size():
		var field := "inputs[%d]" % index
		if not _fields(check, inputs[index], ["id", "label", "kind", "default", "required", "choices", "filters"], field):
			return check.report()
		var item: Dictionary = inputs[index].duplicate(true)
		if not _identifier(check, item.get("id"), field + ".id"):
			return check.report()
		if not check.require(not item.id in input_ids, field + ".id", "Input IDs must be unique."):
			return check.report()
		input_ids.append(item.id)
		if not check.require(_text(item.get("label")), field + ".label", "Provide an input label."):
			return check.report()
		if not check.require(_one_of(item.get("kind"), INPUT_KINDS), field + ".kind", "Input kind must be resource, file, text or choice."):
			return check.report()
		if not item.has("required"):
			item.required = item.kind in ["resource", "file"]
		if not check.require(item.required is bool, field + ".required", "Expected true or false."):
			return check.report()
		if item.kind == "choice":
			var choices: Variant = item.get("choices")
			if not check.require(choices is Array and not choices.is_empty(), field + ".choices", "Declare at least one choice."):
				return check.report()
			var values: Array = []
			var declared: Array = []
			for choice: Variant in choices:
				if not _fields(check, choice, ["label", "value"], field + ".choices"):
					return check.report()
				if not check.require(_text(choice.get("label")), field + ".choices", "Every choice needs a label."):
					return check.report()
				var choice_value := _choice_value(choice.get("value"))
				if not check.require(not choice_value.is_empty(), field + ".choices", "Choice values must be strings or integers."):
					return check.report()
				if not check.require(not _contains(values, choice_value[0]), field + ".choices", "Choice values must be unique."):
					return check.report()
				values.append(choice_value[0])
				declared.append({"label": choice.label, "value": choice_value[0]})
			item.choices = declared
			var default_value := _choice_value(item.get("default", values[0]))
			if not check.require(not default_value.is_empty() and _contains(values, default_value[0]), field + ".default", "Default must be a declared choice value."):
				return check.report()
			item.default = default_value[0]
		else:
			if not check.require(not item.has("choices"), field + ".choices", "Only choice inputs declare choices."):
				return check.report()
			if not item.has("default"):
				item.default = ""
			if not check.require(item.default is String, field + ".default", "Expected text."):
				return check.report()
		var filters: Variant = item.get("filters", [])
		if not check.require(filters is Array and filters.all(func(filter: Variant) -> bool: return filter is String), field + ".filters", "Expected an array of file filters."):
			return check.report()
		if not check.require(filters.is_empty() or item.kind in ["resource", "file"], field + ".filters", "Only resource/file inputs use filters."):
			return check.report()
		result.inputs.append(item)
	var actions: Variant = value.get("actions")
	if not check.require(actions is Array and not actions.is_empty(), "actions", "Declare at least one authoring action."):
		return check.report()
	var action_ids: Array = []
	for index in actions.size():
		var field := "actions[%d]" % index
		if not _fields(check, actions[index], ["id", "label", "kind", "inputs", "scene", "save", "timeout"], field):
			return check.report()
		var item: Dictionary = actions[index].duplicate(true)
		if not _identifier(check, item.get("id"), field + ".id"):
			return check.report()
		if not check.require(not item.id in action_ids, field + ".id", "Action IDs must be unique."):
			return check.report()
		action_ids.append(item.id)
		if not check.require(_text(item.get("label")), field + ".label", "Provide an action label."):
			return check.report()
		if not check.require(_one_of(item.get("kind"), ACTION_KINDS), field + ".kind", "Action kind must be open_scene, run_scene or worker."):
			return check.report()
		if not item.has("inputs"):
			item.inputs = []
		if not check.require(item.inputs is Array and item.inputs.all(func(key: Variant) -> bool: return key is String), field + ".inputs", "Expected input IDs."):
			return check.report()
		var unique := {}
		for key: String in item.inputs:
			unique[key] = true
		if not check.require(unique.size() == item.inputs.size() and unique.keys().all(func(key: String) -> bool: return key in input_ids), field + ".inputs", "Reference each declared input at most once."):
			return check.report()
		if not item.has("save"):
			item.save = item.kind != "open_scene"
		if not check.require(item.save is bool, field + ".save", "Expected true or false."):
			return check.report()
		if item.kind in ["open_scene", "run_scene"]:
			if project_file(check, item.get("scene"), field + ".scene", SCENE_SUFFIXES).is_empty():
				return check.report()
		elif not check.require(not item.has("scene"), field + ".scene", "Worker actions select their own scenes."):
			return check.report()
		if item.kind == "run_scene":
			if not item.has("timeout"):
				item.timeout = 60
			var timeout: Variant = item.timeout
			if not check.require((timeout is int or timeout is float) and is_finite(float(timeout)) and timeout >= 1 and timeout <= 3600, field + ".timeout", "Scene timeout must be 1–3600 seconds."):
				return check.report()
		elif not check.require(not item.has("timeout"), field + ".timeout", "Only run_scene actions declare a scene timeout."):
			return check.report()
		result.actions.append(item)
	if result.actions.any(func(item: Dictionary) -> bool: return item.kind == "worker"):
		if project_file(check, value.get("worker"), "worker", [".py"]).is_empty():
			return check.report()
		result.worker = value.worker
	elif not check.require(not value.has("worker"), "worker", "Remove the worker path when no action uses it."):
		return check.report()
	if value.has("status_action"):
		var status := _declared(result, value.status_action)
		if not check.require(not status.is_empty() and status.kind == "worker" and not status.save, "status_action", "Status must name a worker action with save:false."):
			return check.report()
		result.status_action = value.status_action
	return {"ok": true, "manifest": result}


# Checks a request such as {"action": "validate", "inputs": {...}} against the
# manifest. Returns {"ok": true, "action": declaration, "request": normalized},
# with defaults filled in and file inputs made absolute, or a failed report.
static func normalize_request(manifest: Dictionary, raw: Variant) -> Dictionary:
	var check := Check.new()
	if not _fields(check, raw, ["action", "inputs"], "$request"):
		return check.report()
	var action := _declared(manifest, raw.get("action"))
	if not check.require(not action.is_empty(), "$request.action", "Choose a declared action."):
		return check.report()
	var supplied: Variant = raw.get("inputs", {})
	if not check.require(supplied is Dictionary and supplied.keys().all(func(key: Variant) -> bool: return key in action.inputs), "$request.inputs", "Supply only inputs used by this action."):
		return check.report()
	var definitions := {}
	for item: Dictionary in manifest.inputs:
		definitions[item.id] = item
	var values := {}
	for key: String in action.inputs:
		var item: Dictionary = definitions[key]
		var value: Variant = supplied.get(key, item.default)
		var field := "$request.inputs." + key
		if item.kind == "choice":
			var chosen := _choice_value(value)
			var declared: Array = item.choices.map(func(choice: Dictionary) -> Variant: return choice.value)
			if not check.require(not chosen.is_empty() and _contains(declared, chosen[0]), field, "Choose a declared value."):
				return check.report()
			value = chosen[0]
		else:
			if not check.require(value is String, field, "Expected text."):
				return check.report()
			if not check.require(not item.required or not value.strip_edges().is_empty(), field, "This input is required."):
				return check.report()
			if not value.is_empty() and item.kind == "resource":
				if project_file(check, value, field).is_empty():
					return check.report()
			elif not value.is_empty() and item.kind == "file":
				var file := ""
				if value.begins_with("res://"):
					file = project_file(check, value, field)
					if file.is_empty():
						return check.report()
				else:
					file = _expand_home(value)
					if not file.is_absolute_path():
						file = ProjectSettings.globalize_path("res://").path_join(file)
					file = file.simplify_path()
					if not check.require(FileAccess.file_exists(file) and not DirAccess.dir_exists_absolute(file), field, "File does not exist: " + value):
						return check.report()
				value = file
		values[key] = value
	return {"ok": true, "action": action, "request": {"action": action.id, "inputs": values}}


# Checks that a res:// value names an existing file inside the project and
# returns its absolute path, or "" after recording the problem in `check`.
static func project_file(check: Check, value: Variant, field: String, suffixes: Array = []) -> String:
	if not check.require(value is String and value.begins_with("res://"), field, "Use a res:// project path."):
		return ""
	var relative: String = value.substr(6).get_slice("::", 0)
	var parts := relative.replace("\\", "/").split("/")
	if not check.require(not relative.is_empty() and not ".." in parts and not relative.is_absolute_path(), field, "Use a path inside the project."):
		return ""
	var path := "res://" + relative
	if not check.require(FileAccess.file_exists(path) and not DirAccess.dir_exists_absolute(path), field, "Project file does not exist: " + value):
		return ""
	var suffix := "" if relative.get_extension().is_empty() else "." + relative.get_extension()
	if not check.require(suffixes.is_empty() or suffix in suffixes, field, "Expected one of: " + ", ".join(PackedStringArray(suffixes))):
		return ""
	return ProjectSettings.globalize_path(path)


static func _declared(manifest: Dictionary, id: Variant) -> Dictionary:
	for item: Dictionary in manifest.get("actions", []):
		if id is String and item.id == id:
			return item
	return {}


static func _fields(check: Check, value: Variant, allowed: Array, field: String) -> bool:
	if not check.require(value is Dictionary, field, "Expected an object."):
		return false
	var unknown := PackedStringArray()
	for key: Variant in value:
		if not str(key) in allowed:
			unknown.append(str(key))
	unknown.sort()
	return check.require(unknown.is_empty(), field, "Unknown fields: " + ", ".join(unknown))


static func _identifier(check: Check, value: Variant, field: String) -> bool:
	var pattern := RegEx.create_from_string("^[A-Za-z][A-Za-z0-9_-]{0,63}\\z")
	return check.require(value is String and pattern.search(value) != null, field, "Use a short identifier with letters, numbers, hyphens or underscores.")


static func _text(value: Variant) -> bool:
	return value is String and not value.strip_edges().is_empty()


static func _one_of(value: Variant, options: Array) -> bool:
	return value is String and value in options


# JSON numbers arrive as floats; a whole number is an integer value.
static func _is_integer(value: Variant) -> bool:
	return value is int or (value is float and is_finite(value) and absf(value) <= 9007199254740992.0 and value == floorf(value))


# A declared choice value is a string or an integer. Returns [value], or [] when
# the value has another type.
static func _choice_value(value: Variant) -> Array:
	if value is String:
		return [value]
	if _is_integer(value):
		return [int(value)]
	return []


static func _contains(values: Array, value: Variant) -> bool:
	for existing: Variant in values:
		if typeof(existing) == typeof(value) and existing == value:
			return true
	return false


static func _expand_home(path: String) -> String:
	if path != "~" and not path.begins_with("~/"):
		return path
	var home := OS.get_environment("HOME")
	if home.is_empty():
		home = OS.get_environment("USERPROFILE")
	return path if home.is_empty() else home + path.substr(1)
