extends SceneTree

# Regression test for OdinResourceFormatSaver — saving a .odin script to disk.
# Without the saver, ResourceSaver.save() returns ERR_FILE_UNRECOGNIZED ("failed to save
# script to the filesystem") for both Ctrl+S and the Create-Script wizard. We save to a
# THROWAWAY res:// path (never touching the real scripts) and confirm it persisted.

# Format-on-save style probe. Unsorted imports, flat indentation and a 107-column line
# (once indented by 8) tell the styles apart: the SDK style keeps the import order and the
# line, odinfmt's built-in style sorts the imports, indents with tabs and wraps at 100.
const STYLE_SOURCE := "package probe\n\nimport \"core:strings\"\nimport \"core:fmt\"\n\nprobe :: proc() {\nx := 1\nif x > 0 {\n_ = strings.concatenate({fmt.tprintf(\"%d\", x), \"second_argument_value\", \"third_argument_value_here\"})\n}\n}\n"
const STYLE_HEAD := "package probe\n\nimport \"core:strings\"\nimport \"core:fmt\"\n\nprobe :: proc() {\n"
const STYLE_CALL := "_ = strings.concatenate({fmt.tprintf(\"%d\", x), \"second_argument_value\", \"third_argument_value_here\"})\n"
const SDK_STYLE_OUTPUT := STYLE_HEAD + "    x := 1\n    if x > 0 {\n        " + STYLE_CALL + "    }\n}\n"
const TWO_SPACE_OUTPUT := STYLE_HEAD + "  x := 1\n  if x > 0 {\n    " + STYLE_CALL + "  }\n}\n"
const TAB_OUTPUT := STYLE_HEAD + "\tx := 1\n\tif x > 0 {\n\t\t" + STYLE_CALL + "\t}\n}\n"

func write_text(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()

# Save STYLE_SOURCE to `path` (res:// or absolute) and compare the bytes on disk.
func style_case(src: Script, label: String, path: String, expected: String) -> bool:
	var probe = src.duplicate()
	probe.source_code = STYLE_SOURCE
	var os_path := ProjectSettings.globalize_path(path)
	DirAccess.make_dir_recursive_absolute(os_path.get_base_dir())
	var err = ResourceSaver.save(probe, path)
	var text := ""
	if FileAccess.file_exists(os_path):
		text = FileAccess.get_file_as_string(os_path)
		DirAccess.remove_absolute(os_path)
	if FileAccess.file_exists(os_path + ".uid"):
		DirAccess.remove_absolute(os_path + ".uid")
	if err == OK and text == expected:
		return true
	print("SAVE_TEST_FMT_DEBUG: %s: err=%d text=<%s>" % [label, err, text.replace("\t", "<TAB>")])
	return false

func _initialize() -> void:
	var src = load("res://scripts/hud.odin")    # any real OdinScript provides source text
	var probe := "res://__save_probe.odin"
	var os_path := ProjectSettings.globalize_path(probe)

	var err = ResourceSaver.save(src, probe)
	var on_disk := FileAccess.file_exists(os_path) and FileAccess.get_file_as_string(os_path).length() > 0

	# Clean up the throwaway file regardless of outcome.
	if FileAccess.file_exists(os_path):
		DirAccess.remove_absolute(os_path)
	var uid := os_path + ".uid"
	if FileAccess.file_exists(uid):
		DirAccess.remove_absolute(uid)

	# Regression: saving a NON-script (a scene) to a .odin path must FAIL GRACEFULLY, not crash.
	# The editor's Save-As dialog can pick .odin by accident; the saver's _recognize must reject
	# a non-OdinScript so sv_save never calls Script.get_source_code() on it (that segfaults).
	# Reaching the assertion below at all proves "no crash"; scene_err proves the graceful error.
	var n := Node2D.new()
	var ps := PackedScene.new()
	ps.pack(n)
	var scene_probe := "res://__save_scene_probe.odin"
	var scene_err = ResourceSaver.save(ps, scene_probe)
	var scene_os := ProjectSettings.globalize_path(scene_probe)
	if FileAccess.file_exists(scene_os):
		DirAccess.remove_absolute(scene_os)
	# The editor's Save-Scene dialog builds its filter list AND default filename from
	# ResourceSaver.get_recognized_extensions(scene), which does NOT gate on _recognize —
	# every saver's _get_recognized_extensions must be resource-scoped itself. When ours
	# advertised "odin" unconditionally, the front-registered saver put *.odin first, the
	# dialog defaulted new scenes to "node_2d.odin", and saving died with "Requested file
	# format unknown: odin". Pin: a scene's extension list carries no "odin".
	var scene_exts = ResourceSaver.get_recognized_extensions(ps)
	var scene_exts_ok = scene_exts.has("tscn") and not scene_exts.has("odin")
	n.free()
	var scene_rejected = scene_err != OK

	# The EDITOR'S create-a-new-script flow, distinct from the load-then-save
	# above: the Create-Script dialog mints a FRESH OdinScript (never loaded
	# from disk) and saves it. A regression here surfaces to the user as
	# "requested file format unknown: odin" when they attach a new script — so
	# pin it, and assert the saver advertises "odin" (the extension the dialog
	# validates against before it will even offer to save).
	var fresh = ClassDB.instantiate("OdinScript")
	var fresh_ok := false
	if fresh != null:
		fresh.set("source_code", "//gd:extends Node\n//gd:class Fresh\npackage showcase_scripts\n")
		var fresh_probe := "res://__save_fresh_probe.odin"
		var fresh_os := ProjectSettings.globalize_path(fresh_probe)
		var fresh_err = ResourceSaver.save(fresh, fresh_probe)
		var fresh_exts = ResourceSaver.get_recognized_extensions(fresh)
		fresh_ok = fresh_err == OK and FileAccess.file_exists(fresh_os) and fresh_exts.has("odin")
		if FileAccess.file_exists(fresh_os):
			DirAccess.remove_absolute(fresh_os)
		var fresh_uid := fresh_os + ".uid"
		if FileAccess.file_exists(fresh_uid):
			DirAccess.remove_absolute(fresh_uid)
		if not fresh_ok:
			print("SAVE_TEST_FRESH_DEBUG: err=%d exts=%s" % [fresh_err, fresh_exts])

	# TEMPLATE PACKAGE FIXUP: a fresh template declares `package scripts` (the
	# dialog can't know the destination), and saved NEXT TO siblings declaring
	# another package that's a guaranteed build break — the saver must rewrite
	# the line to match the siblings on the way to disk. (The probe above, at
	# the project root with no siblings, pins the no-op case.)
	var fixup_ok := false
	var fx = ClassDB.instantiate("OdinScript")
	if fx != null:
		fx.set("source_code", "//gd:extends Node
//gd:class FixMe
package scripts
")
		var fx_probe := "res://scripts/__fixup_probe.odin"
		var fx_os := ProjectSettings.globalize_path(fx_probe)
		var fx_err = ResourceSaver.save(fx, fx_probe)
		var fx_text := ""
		if FileAccess.file_exists(fx_os):
			fx_text = FileAccess.get_file_as_string(fx_os)
			DirAccess.remove_absolute(fx_os)
		var fx_uid := fx_os + ".uid"
		if FileAccess.file_exists(fx_uid):
			DirAccess.remove_absolute(fx_uid)
		fixup_ok = fx_err == OK and fx_text.contains("package showcase_scripts") and not fx_text.contains("package scripts
")
		if not fixup_ok:
			print("SAVE_TEST_FIXUP_DEBUG: err=%d text=<%s>" % [fx_err, fx_text])

	# Format on save (core/format.odin): with the setting EXPLICITLY on (outside the editor
	# the default never formats) and odinfmt reachable, the BYTES ON DISK must come out
	# formatted in the style of the nearest odinfmt.json at or above the saved file, or the
	# SDK style when there is none. Gated: run.sh sets SAVE_TEST_EXPECT_FMT (and the
	# SAVE_TEST_STYLE_DIR scratch directory) only when odinfmt is on PATH, so environments
	# without ols still pass.
	var fmt_ok := true
	if OS.get_environment("SAVE_TEST_EXPECT_FMT") == "1":
		ProjectSettings.set_setting("odin_godot/format_on_save", true)
		var style_dir := OS.get_environment("SAVE_TEST_STYLE_DIR")
		# tests/showcase has no odinfmt.json; the repository root's is the nearest.
		fmt_ok = style_case(src, "repository odinfmt.json", "res://__save_style_probe.odin", SDK_STYLE_OUTPUT) and fmt_ok
		# Nothing at or above the file: the SDK style, not odinfmt's built-in tabs/100 columns.
		fmt_ok = style_case(src, "no odinfmt.json", style_dir + "/none/probe.odin", SDK_STYLE_OUTPUT) and fmt_ok
		# A config two directories up applies.
		write_text(style_dir + "/two/odinfmt.json", "{\"tabs\": false, \"spaces\": 2, \"character_width\": 120, \"sort_imports\": false}\n")
		fmt_ok = style_case(src, "parent odinfmt.json", style_dir + "/two/a/b/probe.odin", TWO_SPACE_OUTPUT) and fmt_ok
		# The nearest config wins over one further up.
		write_text(style_dir + "/two/nested/odinfmt.json", "{\"tabs\": true, \"tabs_width\": 4, \"character_width\": 120, \"sort_imports\": false}\n")
		fmt_ok = style_case(src, "nearest odinfmt.json", style_dir + "/two/nested/probe.odin", TAB_OUTPUT) and fmt_ok

	# UIDs: ResourceSaver.set_uid asks every saver in turn, without checking the path, and
	# stops at the first that answers OK. The Odin saver is registered first and stores no
	# UIDs, so it must decline; when it answered OK, the editor's UID updates for scenes and
	# resources (after a move, for example) never reached their files. Pin: a scene's new UID
	# lands in the scene file.
	var uid_ok := false
	var uid_scene := "res://__save_uid_probe.tscn"
	var uid_os := ProjectSettings.globalize_path(uid_scene)
	var uid_node := Node2D.new()
	var uid_packed := PackedScene.new()
	uid_packed.pack(uid_node)
	uid_node.free()
	var uid_save_err := ResourceSaver.save(uid_packed, uid_scene)
	var new_uid := ResourceUID.create_id()
	var uid_err := ResourceSaver.set_uid(uid_scene, new_uid)
	var uid_header := ""
	if FileAccess.file_exists(uid_os):
		uid_header = FileAccess.get_file_as_string(uid_os).get_slice("\n", 0)
		DirAccess.remove_absolute(uid_os)
	uid_ok = uid_save_err == OK and uid_err == OK and uid_header.contains(ResourceUID.id_to_text(new_uid))
	if not uid_ok:
		print("SAVE_TEST_UID_DEBUG: save=%d set_uid=%d header=<%s>" % [uid_save_err, uid_err, uid_header])

	var ok = err == OK and on_disk and scene_rejected and scene_exts_ok and fresh_ok and fixup_ok and fmt_ok and uid_ok
	if ok:
		print("SAVE_TEST_OK")
	else:
		print("SAVE_TEST_FAIL: err=%d on_disk=%s scene_err=%d scene_exts=%s fresh_ok=%s fixup_ok=%s fmt_ok=%s uid_ok=%s" % [err, on_disk, scene_err, scene_exts, fresh_ok, fixup_ok, fmt_ok, uid_ok])
	quit(0 if ok else 1)
