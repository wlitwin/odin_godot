extends SceneTree

# Run as `--editor --headless --script probe.gd`. The headless editor's external-editor
# override must already be set when the main loop starts, and saving the project
# settings must not write it to project.godot (run.sh checks the file afterwards).

const KEY := "editor_overrides/text_editor/external/use_external_editor"

func _initialize() -> void:
	var active: bool = ProjectSettings.has_setting(KEY) and ProjectSettings.get_setting(KEY) == false
	var err := ProjectSettings.save()
	if active and err == OK:
		print("EDITOR_REOPEN_PROBE_OK")
	else:
		print("EDITOR_REOPEN_PROBE_FAIL: active=%s save=%d" % [active, err])
	quit(0 if active and err == OK else 1)
