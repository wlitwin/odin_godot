extends SceneTree

func _initialize() -> void:
	var visuals: GDScript = load("res://visuals.gd")
	var packed: PackedScene = load("res://shapes-final.tscn")
	var scene := packed.instantiate()
	var world: Box3DWorld3D = scene.get_node("World")
	var definition := world.box3d_definition_json()
	var placed: Dictionary = visuals.read(world)
	var crate: Box3DShape3D = world.get_node("Crate").shapes[0]
	var ok: bool = visuals.same(JSON.parse_string(FileAccess.get_file_as_string("res://shapes-expected.json")), JSON.parse_string(definition))
	ok = ok and visuals.same(JSON.parse_string(FileAccess.get_file_as_string("res://visuals-expected.json")), JSON.parse_string(JSON.stringify(placed)))
	ok = ok and crate.category_bits == 6 and crate.mask_bits == 5
	scene.free()
	packed = null
	var saved: Box3DShape3D = load("res://saved-filter.tres")
	ok = ok and saved.category_bits == 6 and saved.mask_bits == 4294967294
	if not ok:
		push_error("SHAPES_RELOAD_FAIL: saved shapes, layers or visuals differ after reload " + definition + " " + JSON.stringify(placed))
		quit(1)
		return
	print("BOX3D_SHAPES_RELOAD_OK")
	quit()
