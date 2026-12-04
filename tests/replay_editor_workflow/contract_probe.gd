extends SceneTree

# Runs the dock's GDScript contract over the cases contracts_test.py prepared,
# so the test can compare every outcome with replay/editor/manifest.py.

const Manifest = preload("res://addons/replay_authoring/manifest.gd")
const Job = preload("res://addons/replay_authoring/job.gd")


func _initialize() -> void:
	var cases: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cases.json"))
	var results := {"manifests": [], "requests": [], "reports": [], "compile": []}
	for name: String in cases.manifests:
		_copy("res://cases/" + name, Manifest.PATH)
		results.manifests.append(_outcome(Manifest.load_manifest()))
	_copy("res://cases/base.json", Manifest.PATH)
	var loaded := Manifest.load_manifest()
	for request: Variant in cases.requests:
		var checked := Manifest.normalize_request(loaded.manifest, request)
		var outcome := _outcome(checked)
		if checked.ok:
			outcome.request = checked.request
		results.requests.append(outcome)
	var report_file := ProjectSettings.globalize_path("res://probe-report.json")
	for item: Dictionary in cases.reports:
		if FileAccess.file_exists(report_file):
			DirAccess.remove_absolute(report_file)
		if item.report != null:
			FileAccess.open(report_file, FileAccess.WRITE).store_string(item.report)
		var report := Job.scene_report("res://preview.tscn", int(item.code), item.output, report_file)
		results.reports.append({"ok": report.ok, "issues": report.issues.size(), "message": report.get("message", "")})
	var project := ProjectSettings.globalize_path("res://")
	results.compile = Job.compile_issues(project + "scripts/orbit.odin(12:5) Error: Undeclared name\n/elsewhere/godot.odin(3:1) Error: outside\n")
	var output := FileAccess.open("res://results.json", FileAccess.WRITE)
	output.store_string(JSON.stringify(results, "  "))
	output.close()
	print("REPLAY_CONTRACT_PROBE_DONE")
	quit()


func _outcome(result: Dictionary) -> Dictionary:
	if result.ok:
		return {"ok": true}
	return {"ok": false, "path": result.issues[0].path, "message": result.issues[0].message}


func _copy(source: String, target: String) -> void:
	var file := FileAccess.open(target, FileAccess.WRITE)
	file.store_string(FileAccess.get_file_as_string(source))
	file.close()
