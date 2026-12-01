extends SceneTree

# Run as `--editor --headless --script edit.gd` with EDIT_SCRIPT (a res:// path) and
# EDIT_MODE set. Opens the script in the script editor and types APPENDED at the end of
# its buffer, as a user would. Then:
#   EDIT_MODE=save  saves through the script editor (Godot's own save path, including its
#                   on-save indentation conversion), then quits;
#   EDIT_MODE=quit  quits with the edit unsaved, so the editor's exit flush saves the tab.
# run.sh checks the bytes on disk afterwards.

const APPENDED := "\nreopen_probe :: proc() -> int {\n    value := 1\n    return value\n}\n"

func _initialize() -> void:
	run()

func run() -> void:
	var path := OS.get_environment("EDIT_SCRIPT")
	var mode := OS.get_environment("EDIT_MODE")
	for frame in 600:
		await process_frame
		if not EditorInterface.get_resource_filesystem().is_scanning():
			break
	var script: Script = load(path)
	EditorInterface.edit_script(script)
	await process_frame
	var edit: CodeEdit = null
	var current := EditorInterface.get_script_editor().get_current_editor()
	if current != null:
		edit = current.get_base_editor() as CodeEdit
	if edit == null:
		print("EDITOR_REOPEN_EDIT_FAIL: no script editor tab for %s" % path)
		quit(1)
		return
	var last := edit.get_line_count() - 1
	edit.set_caret_line(last)
	edit.set_caret_column(edit.get_line(last).length())
	edit.insert_text_at_caret(APPENDED)
	if mode == "save":
		EditorInterface.get_script_editor().save_all_scripts()
	print("EDITOR_REOPEN_EDIT_DONE mode=%s" % mode)
	quit(0)
