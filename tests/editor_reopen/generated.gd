extends SceneTree

# Run as `--editor --headless --script generated.gd` in a project whose saved editor layout
# lists the generated res://scripts/odin_godot_scripts.gen.odin. A generated file opens
# in the script editor as a read-only script that cannot be attached to a node, and an
# authored script still can be.

const GENERATED := "res://scripts/odin_godot_scripts.gen.odin"
const AUTHORED := "res://scripts/mover.odin"

var failures: PackedStringArray = []

func _initialize() -> void:
	run()

func check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)

func run() -> void:
	for frame in 600:
		await process_frame
		if not EditorInterface.get_resource_filesystem().is_scanning():
			break
	var editor := EditorInterface.get_script_editor()
	var reopened := false
	for open in editor.get_open_scripts():
		if open.resource_path == GENERATED:
			reopened = true
	check(reopened, "the saved tab for the generated file was not reopened")
	check(EditorInterface.get_resource_filesystem().get_file_type(GENERATED) == "",
		"the FileSystem catalog lists the generated file as a resource type")

	var generated: Script = load(GENERATED)
	check(generated != null, "the generated file does not load as a script")
	if generated != null:
		check(generated.is_abstract(), "a generated script must report itself abstract")
		check(not generated.can_instantiate(), "a generated script must not instantiate")
		var node := Node.new()
		node.set_script(generated)
		check(node.get_script() == null, "a generated script was attached to a node")
		node.free()

		EditorInterface.edit_script(generated)
		for frame in 10:
			await process_frame
		var current := editor.get_current_editor()
		var edit: CodeEdit = null
		if current != null:
			edit = current.get_base_editor() as CodeEdit
		check(edit != null, "no script editor tab for the generated file")
		if edit != null:
			check(edit.get_text() == generated.source_code, "the generated tab does not show the file")
			check(not edit.editable, "the generated file's tab must be read-only")

	var authored: Script = load(AUTHORED)
	check(authored != null and not authored.is_abstract(), "an authored script must not be abstract")
	if authored != null:
		var holder := Node2D.new()
		holder.set_script(authored)
		check(holder.get_script() == authored, "an authored script could not be attached to a node")
		holder.free()

	if failures.is_empty():
		print("EDITOR_REOPEN_GENERATED_OK")
	else:
		for failure in failures:
			print("EDITOR_REOPEN_GENERATED_FAIL: %s" % failure)
	quit(0 if failures.is_empty() else 1)
