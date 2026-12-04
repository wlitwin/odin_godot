@tool
extends EditorPlugin

var camera: Camera3D

func _enter_tree() -> void:
	if OS.get_environment("BOX3D_SHAPES_CHECK") == "1": call_deferred("run")

func need(ok: bool, message: String) -> bool:
	if not ok:
		push_error("BOX3D_SHAPES_FAIL: " + message)
		get_tree().quit(1)
	return ok

func own(root: Node, node: Node) -> void:
	for child in node.get_children():
		child.owner = root
		own(root, child)

func near(a: Variant, b: Variant) -> bool:
	if a is float: return absf(a - b) < 0.001
	if a is Vector3: return a.distance_to(b) < 0.001
	if a is Transform3D: return a.origin.distance_to(b.origin) < 0.001 and a.basis.is_equal_approx(b.basis)
	return false

func body(parent: Node, name_: String, key: String, shape: Box3DShape3D, transform: Transform3D) -> Box3DBody3D:
	var result := Box3DBody3D.new()
	result.name = name_
	result.stable_key = key
	result.transform = transform
	result.shapes = [shape]
	parent.add_child(result)
	return result

func visual(parent: Node, name_: String, mesh: Mesh, transform: Transform3D) -> MeshInstance3D:
	var result := MeshInstance3D.new()
	result.name = name_
	result.mesh = mesh
	result.transform = transform
	parent.add_child(result)
	return result

func box_mesh(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh

func fixture() -> Node3D:
	var scene := Node3D.new()
	scene.name = "Scene"
	var world := Box3DWorld3D.new()
	world.name = "World"
	world.stable_key = "shapes.world"
	scene.add_child(world)
	# Crate: a box on the Player layer that collides with World and Cargo, and a matching BoxMesh.
	var crate_shape := Box3DBoxShape3D.new()
	crate_shape.stable_key = "crate.shape"
	crate_shape.category_bits = 2
	crate_shape.mask_bits = 5
	var crate := body(world, "Crate", "crate", crate_shape, Transform3D(Basis(Vector3.UP, 0.4), Vector3(1, 2, 3)))
	visual(crate, "Visual", box_mesh(Vector3.ONE), Transform3D.IDENTITY)
	# Ball: a sphere with a larger, raised sphere visual.
	var ball_shape := Box3DSphereShape3D.new()
	ball_shape.stable_key = "ball.shape"
	var ball := body(world, "Ball", "ball", ball_shape, Transform3D(Basis.IDENTITY, Vector3(-3, 1, 0)))
	var sphere := SphereMesh.new()
	sphere.radius = 0.6
	sphere.height = 1.2
	visual(ball, "Visual", sphere, Transform3D(Basis.IDENTITY, Vector3(0, 0.2, 0)))
	# Pill: an upright capsule; its visual lies along X below a turned, raised group.
	var pill_shape := Box3DCapsuleShape3D.new()
	pill_shape.stable_key = "pill.shape"
	pill_shape.radius = 0.25
	var pill := body(world, "Pill", "pill", pill_shape, Transform3D(Basis.IDENTITY, Vector3(3, 1, -2)))
	var group := Node3D.new()
	group.name = "Group"
	group.transform = Transform3D(Basis(Vector3.BACK, PI / 2), Vector3(0, 0.1, 0))
	pill.add_child(group)
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.3
	capsule.height = 2.0
	visual(group, "Visual", capsule, Transform3D.IDENTITY)
	# Mixed: shapes and visuals in different orders do not pair.
	var mixed := body(world, "Mixed", "mixed", Box3DBoxShape3D.new(), Transform3D(Basis.IDENTITY, Vector3(0, 1, 6)))
	mixed.shapes = [mixed.shapes[0], Box3DSphereShape3D.new()]
	visual(mixed, "Round", SphereMesh.new(), Transform3D.IDENTITY)
	visual(mixed, "Square", box_mesh(Vector3.ONE), Transform3D.IDENTITY)
	own(scene, scene)
	return scene

func property_info(object: Object, name_: String) -> Dictionary:
	for property in object.get_property_list():
		if property.name == name_: return property
	return {}

func inspector_property(object: Object, property: StringName) -> EditorProperty:
	for control in get_editor_interface().get_inspector().find_children("*", "EditorProperty", true, false):
		if control.get_edited_object() == object and control.get_edited_property() == property: return control
	return null

func check_layers(shape: Box3DShape3D) -> bool:
	for object in [Box3DBoxShape3D.new(), Box3DCharacterConfig3D.new()]:
		for name_ in ["category_bits", "mask_bits"]:
			var info := property_info(object, name_)
			if not need(info.get("type") == TYPE_INT and info.get("hint") == PROPERTY_HINT_LAYERS_3D_PHYSICS, "%s.%s is a 3D physics layer field: %s" % [object.get_class(), name_, info]): return false
		if not need(object.category_bits == 1 and object.mask_bits == 4294967295, "default layer and mask bits are unchanged"): return false
	# Text saved before the fields became layer flags loads with the same bits.
	var file := FileAccess.open("res://saved-filter.tres", FileAccess.WRITE)
	file.store_string('[gd_resource type="Resource" script_class="Box3DBoxShape3D" format=3]\n[ext_resource type="Script" path="res://addons/box3d_authoring/box_shape_3d.gd" id="1"]\n[resource]\nscript = ExtResource("1")\nstable_key = "saved.filter"\ncategory_bits = 6\nmask_bits = 4294967294\n')
	file.close()
	var saved: Box3DShape3D = ResourceLoader.load("res://saved-filter.tres", "", ResourceLoader.CACHE_MODE_IGNORE)
	if not need(saved.category_bits == 6 and saved.mask_bits == 4294967294, "saved bits load unchanged"): return false
	# Values outside the 32 layers are reported, never truncated.
	for bits in [[1 << 32, 1], [1, -1], [1, 1 << 40]]:
		var probe := Box3DBoxShape3D.new()
		probe.stable_key = "probe.shape"
		probe.category_bits = bits[0]
		probe.mask_bits = bits[1]
		var errors: Array = []
		probe.box3d_shape_definition("shape", errors, "dynamic", false)
		if not need(errors.any(func(error): return error.path == "shape.filter" and error.code == "Dimension"), "out-of-range bits %s are reported" % [bits]): return false
		var config := Box3DCharacterConfig3D.new()
		config.category_bits = bits[0]
		config.mask_bits = bits[1]
		errors = []
		config.box3d_character_config("config", errors)
		if not need(errors.any(func(error): return error.path == "config.filter"), "out-of-range character bits %s are reported" % [bits]): return false
	var top := Box3DBoxShape3D.new()
	top.stable_key = "top.shape"
	top.category_bits = 0xFFFFFFFF
	var accepted: Array = []
	top.box3d_shape_definition("shape", accepted, "dynamic", false)
	if not need(accepted.is_empty(), "all 32 layers are accepted: " + str(accepted)): return false
	# The Inspector shows Godot's layer grid with the project's layer names.
	get_editor_interface().edit_resource(shape)
	for _frame in 4: await get_tree().process_frame
	var editor := inspector_property(shape, &"category_bits")
	if not need(editor != null and editor.get_class() == "EditorPropertyLayers", "category_bits uses Godot's layer editor: " + (editor.get_class() if editor != null else "none")): return false
	if not need(inspector_property(shape, &"mask_bits") != null and inspector_property(shape, &"mask_bits").get_class() == "EditorPropertyLayers", "mask_bits uses Godot's layer editor"): return false
	# The menu button beside the grid lists every layer by its project name.
	var names: Array = []
	for button in editor.find_children("*", "TextureButton", true, false): button.pressed.emit()
	for menu in editor.find_children("*", "PopupMenu", false, false):
		for i in range(menu.item_count): names.append(menu.get_item_text(i))
		menu.hide()
	if not need("Player" in names and "Cargo" in names, "layer menu lists the project's layer names: " + str(names)): return false
	# A layer click is an ordinary undoable Inspector edit of the same integer.
	editor.emit_changed(&"category_bits", 6)
	if not need(shape.category_bits == 6, "layer edit changes the bits"): return false
	var history := get_undo_redo().get_history_undo_redo(get_undo_redo().get_object_history_id(shape))
	history.undo()
	if not need(shape.category_bits == 2, "layer edit undo"): return false
	history.redo()
	if not need(shape.category_bits == 6, "layer edit redo"): return false
	print("BOX3D_SHAPES_LAYERS_OK")
	return true

func gizmo_of(node: Node3D, addon: EditorPlugin) -> EditorNode3DGizmo:
	node.update_gizmos()
	for item in node.get_gizmos():
		if item.get_plugin() == addon.gizmos: return item
	return null

func look(target: Vector3, view: Vector3) -> void:
	camera.global_position = target + view
	camera.look_at(target, Vector3.UP if absf(view.normalized().dot(Vector3.UP)) < 0.9 else Vector3.BACK)

# Drags handle `id` so that its pointer ray passes through `target`.
func drag(addon: EditorPlugin, gizmo: EditorNode3DGizmo, id: int, target: Vector3, view: Vector3, cancel := false, symmetric := false) -> void:
	look(target, view)
	var restore: Variant = addon.gizmos._get_handle_value(gizmo, id, false)
	if symmetric: key(KEY_ALT, true)
	addon.gizmos._set_handle(gizmo, id, false, camera, camera.unproject_position(target))
	if symmetric: key(KEY_ALT, false)
	addon.gizmos._commit_handle(gizmo, id, false, restore, cancel)

func key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func check_handles(addon: EditorPlugin, scene: Node3D) -> bool:
	var world: Box3DWorld3D = scene.get_node("World")
	var crate: Box3DBody3D = world.get_node("Crate")
	var ball: Box3DBody3D = world.get_node("Ball")
	var pill: Box3DBody3D = world.get_node("Pill")
	var history := get_undo_redo().get_history_undo_redo(get_undo_redo().get_object_history_id(scene))
	get_editor_interface().set_main_screen_editor("3D")
	get_editor_interface().edit_node(crate)
	for _frame in 4: await get_tree().process_frame
	camera = get_editor_interface().get_editor_viewport_3d(0).get_camera_3d()
	var gizmo := gizmo_of(crate, addon)
	if not need(gizmo != null, "registered body gizmo"): return false
	var handles := Box3DEditorShapeHandles.handles(crate)
	# A shape centered on the body's origin leaves that point to the body itself.
	if not need(handles.ids == PackedInt32Array([1, 2, 3, 4, 5, 6]) and near(handles.points[0], Vector3(0.5, 0, 0)) and near(handles.points[3], Vector3(0, -0.5, 0)), "box face handles: " + str(handles)): return false
	if not need(Box3DEditorShapeHandles.handle_name(1) == "Shape 1 size X+" and Box3DEditorShapeHandles.handle_name(16) == "Shape 2 position", "handle names"): return false
	var shape: Box3DBoxShape3D = crate.shapes[0]
	var front := crate.global_basis.z * 6.0 + crate.global_basis.y * 2.0
	# Dragging the +X face out by 0.5 keeps the -X face in place.
	var version := history.get_version()
	drag(addon, gizmo, 1, crate.global_transform * Vector3(1.0, 0, 0), front, true)
	if not need(shape.half_extents == Vector3(0.5, 0.5, 0.5) and shape.local_pose == Transform3D.IDENTITY and history.get_version() == version, "cancelled drag restores the exact shape without history"): return false
	drag(addon, gizmo, 1, crate.global_transform * Vector3(1.0, 0, 0), front)
	if not need(near(shape.half_extents, Vector3(0.75, 0.5, 0.5)) and near(shape.local_pose.origin, Vector3(0.25, 0, 0)), "one-sided face drag: %s %s" % [shape.half_extents, shape.local_pose.origin]): return false
	var resized := [shape.half_extents, shape.local_pose]
	history.undo()
	if not need(shape.half_extents == Vector3(0.5, 0.5, 0.5) and shape.local_pose == Transform3D.IDENTITY, "face drag undo"): return false
	history.redo()
	if not need(shape.half_extents == resized[0] and shape.local_pose == resized[1], "face drag redo"): return false
	handles = Box3DEditorShapeHandles.handles(crate)
	if not need(handles.ids[-1] == 0 and near(handles.points[-1], Vector3(0.25, 0, 0)), "an offset shape has a position handle at its center: " + str(handles)): return false
	# Alt resizes both sides about the center.
	drag(addon, gizmo, 4, crate.global_transform * Vector3(0.25, -0.8, 0), front, false, true)
	if not need(near(shape.half_extents, Vector3(0.75, 0.8, 0.5)) and near(shape.local_pose.origin, Vector3(0.25, 0, 0)), "symmetric face drag: %s %s" % [shape.half_extents, shape.local_pose.origin]): return false
	# The position handle moves the shape within its body, in the view plane.
	look(crate.global_transform * Vector3(0.25, 0, 0), front)
	var moved_to := crate.global_transform * Vector3(0.25, 0, 0) + camera.global_basis.x * 0.3 + camera.global_basis.y * 0.2
	drag(addon, gizmo, 0, moved_to, front)
	if not need(near(crate.global_transform * shape.local_pose.origin, moved_to) and near(shape.half_extents, Vector3(0.75, 0.8, 0.5)), "position handle drag"): return false
	history.undo()
	if not need(near(shape.local_pose.origin, Vector3(0.25, 0, 0)), "position drag undo"): return false
	# Sphere radius.
	var ball_gizmo := gizmo_of(ball, addon)
	drag(addon, ball_gizmo, 7, ball.global_transform * Vector3(0.8, 0, 0), Vector3(0, 2, 6))
	if not need(near(ball.shapes[0].radius, 0.8), "sphere radius drag: %s" % ball.shapes[0].radius): return false
	# Capsule: end B moves alone; Alt moves both ends; the radius handle sits beside the middle.
	var pill_shape: Box3DCapsuleShape3D = pill.shapes[0]
	var pill_gizmo := gizmo_of(pill, addon)
	drag(addon, pill_gizmo, 9, pill.global_transform * Vector3(0, 1.25, 0), Vector3(0, 0, 6))
	if not need(near(pill_shape.centers_a, Vector3(0, -0.5, 0)) and near(pill_shape.centers_b, Vector3(0, 1.0, 0)), "capsule end drag: %s %s" % [pill_shape.centers_a, pill_shape.centers_b]): return false
	drag(addon, pill_gizmo, 8, pill.global_transform * Vector3(0, -1.25, 0), Vector3(0, 0, 6), false, true)
	if not need(near(pill_shape.centers_a, Vector3(0, -1.0, 0)) and near(pill_shape.centers_b, Vector3(0, 1.5, 0)), "symmetric capsule end drag: %s %s" % [pill_shape.centers_a, pill_shape.centers_b]): return false
	var side: Vector3 = Box3DEditorShapeHandles.handles(pill).points[0]
	if not need(near(side, Vector3(0, 0.25, -0.25)), "capsule radius handle beside the middle: %s" % side): return false
	drag(addon, pill_gizmo, 7, pill.global_transform * Vector3(0, 0.25, -0.4), Vector3(6, 0, 0))
	if not need(near(pill_shape.radius, 0.4), "capsule radius drag: %s" % pill_shape.radius): return false
	# A body inside a closed scene instance cannot store shape edits.
	var source := Box3DBody3D.new()
	source.name = "Closed"
	source.stable_key = "closed.body"
	source.shapes = [Box3DBoxShape3D.new()]
	var group := Node3D.new()
	group.name = "Prefab"
	group.add_child(source)
	own(group, group)
	var packed := PackedScene.new()
	if not need(packed.pack(group) == OK and ResourceSaver.save(packed, "res://closed-prefab.tscn") == OK, "save closed prefab"): return false
	group.free()
	var instance: Node = (load("res://closed-prefab.tscn") as PackedScene).instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
	world.add_child(instance)
	instance.owner = scene
	var closed: Box3DBody3D = instance.get_node("Closed")
	var stranger := EditorNode3DGizmo.new()
	stranger.set_node_3d(closed)
	look(closed.global_transform * Vector3(1, 0, 0), Vector3(0, 0, 6))
	addon.gizmos._set_handle(stranger, 1, false, camera, camera.unproject_position(closed.global_transform * Vector3(1, 0, 0)))
	if not need(closed.shapes[0].half_extents == Vector3(0.5, 0.5, 0.5), "closed instance shapes have no editable handles"): return false
	instance.free()
	print("BOX3D_SHAPES_HANDLES_OK")
	return true

func fit_control(body_node: Box3DBody3D) -> Box3DVisualFitControl:
	for control in get_editor_interface().get_inspector().find_children("*", "", true, false):
		if control is Box3DVisualFitControl and control.body() == body_node: return control
	return null

func check_fit(addon: EditorPlugin, scene: Node3D) -> bool:
	var world: Box3DWorld3D = scene.get_node("World")
	var crate: Box3DBody3D = world.get_node("Crate")
	var ball: Box3DBody3D = world.get_node("Ball")
	var pill: Box3DBody3D = world.get_node("Pill")
	var mixed: Box3DBody3D = world.get_node("Mixed")
	var history := get_undo_redo().get_history_undo_redo(get_undo_redo().get_object_history_id(scene))
	var report := Box3DEditorVisualFit.compare(crate)
	if not need(report.ok and report.states == ["differ"], "resized crate shape now differs from its visual: " + str(report)): return false
	get_editor_interface().edit_node(crate)
	for _frame in 4: await get_tree().process_frame
	var control := fit_control(crate)
	if not need(control != null and "differ" in control.status.text and not control.fit_visual.disabled and not control.fit_shape.disabled, "Inspector reports the difference and offers both fits"): return false
	var visual: MeshInstance3D = crate.get_node("Visual")
	var shape: Box3DBoxShape3D = crate.shapes[0]
	var before := [shape.half_extents, shape.local_pose]
	control.fit_visual.pressed.emit()
	if not need(near(visual.mesh.size, Vector3(1.5, 1.6, 1.0)) and near(visual.transform, shape.local_pose), "fit visual to shape: %s %s" % [visual.mesh.size, visual.transform]): return false
	if not need(shape.half_extents == before[0] and shape.local_pose == before[1], "fitting the visual leaves the shape alone"): return false
	if not need(Box3DEditorVisualFit.compare(crate).states == ["match"] and "match" in control.status.text and control.fit_visual.disabled, "fitted pair matches and the Inspector says so"): return false
	history.undo()
	if not need(visual.mesh.size == Vector3.ONE and visual.transform == Transform3D.IDENTITY, "fit undo restores mesh and placement"): return false
	history.redo()
	if not need(near(visual.mesh.size, Vector3(1.5, 1.6, 1.0)), "fit redo"): return false
	# A deliberate difference stays: later edits never resize the other side.
	get_undo_redo().create_action("Widen crate visual", UndoRedo.MERGE_DISABLE, scene)
	get_undo_redo().add_do_property(visual.mesh, &"size", Vector3(2.0, 1.6, 1.0))
	get_undo_redo().add_undo_property(visual.mesh, &"size", visual.mesh.size)
	get_undo_redo().commit_action()
	for _frame in 2: await get_tree().process_frame
	if not need(shape.half_extents == before[0] and Box3DEditorVisualFit.compare(crate).states == ["differ"] and "differ" in control.status.text, "a deliberate difference is kept and reported"): return false
	# Fit the sphere shape to its raised, larger visual.
	var result: Dictionary = addon.fit_shapes_to_visuals(ball)
	var ball_shape: Box3DSphereShape3D = ball.shapes[0]
	if not need(result.get("ok", false) and near(ball_shape.radius, 0.6) and near(ball_shape.center, Vector3(0, 0.2, 0)) and Box3DEditorVisualFit.compare(ball).states == ["match"], "fit sphere shape to visual: %s %s" % [ball_shape.radius, ball_shape.center]): return false
	# A non-uniform sphere scale cannot be fitted.
	ball_shape.scale = Vector3(1, 2, 1)
	var refused := Box3DEditorVisualFit.plan_fit_shapes(ball, scene)
	var state: String = Box3DEditorVisualFit.compare(ball).states[0]
	ball_shape.scale = Vector3.ONE
	if not need(not refused.get("ok", true) and "uniform" in state, "non-uniform sphere refused: " + state): return false
	# Fit the capsule visual, below a turned group, to the resized capsule.
	result = addon.fit_visuals_to_shapes(pill)
	var capsule: CapsuleMesh = pill.get_node("Group/Visual").mesh
	if not need(result.get("ok", false) and Box3DEditorVisualFit.compare(pill).states == ["match"] and near(capsule.radius, 0.4) and near(capsule.height, 3.3), "fit capsule visual to shape: %s %s %s" % [result, capsule.radius, capsule.height]): return false
	# Then fit the shape back to a changed visual.
	capsule.height = 4.0
	result = addon.fit_shapes_to_visuals(pill)
	var pill_shape: Box3DCapsuleShape3D = pill.shapes[0]
	if not need(result.get("ok", false) and near(pill_shape.centers_a.distance_to(pill_shape.centers_b), 3.2) and pill_shape.centers_b.y > pill_shape.centers_a.y and Box3DEditorVisualFit.compare(pill).states == ["match"], "fit capsule shape to visual keeps its ends: %s %s" % [pill_shape.centers_a, pill_shape.centers_b]): return false
	# Shapes and visuals that do not pair in order are explained, not guessed.
	report = Box3DEditorVisualFit.compare(mixed)
	if not need(not report.ok and "needs a BoxMesh" in report.message and not Box3DEditorVisualFit.plan_fit_shapes(mixed, scene).get("ok", true), "unpaired shapes are explained: " + str(report)): return false
	get_editor_interface().edit_node(mixed)
	for _frame in 3: await get_tree().process_frame
	control = fit_control(mixed)
	if not need(control != null and control.visible and not control.fit_shape.visible, "unpaired body shows the reason without fit buttons"): return false
	print("BOX3D_SHAPES_FIT_OK")
	return true

func run() -> void:
	for _frame in 4: await get_tree().process_frame
	var plugins := get_tree().get_nodes_in_group("box3d_authoring_editor_plugin")
	if not need(plugins.size() == 1, "registered plugin"): return
	var addon: EditorPlugin = plugins[0]
	var source := fixture()
	var packed := PackedScene.new()
	if not need(packed.pack(source) == OK and ResourceSaver.save(packed, "res://shapes.tscn") == OK, "save fixture"): return
	source.free()
	packed = null
	get_editor_interface().open_scene_from_path("res://shapes.tscn")
	for _frame in 6: await get_tree().process_frame
	var scene := get_editor_interface().get_edited_scene_root()
	var world: Box3DWorld3D = scene.get_node("World")
	if not need(Box3DEditorVisualFit.compare(world.get_node("Crate")).states == ["match"] and Box3DEditorVisualFit.compare(world.get_node("Ball")).states == ["differ"] and Box3DEditorVisualFit.compare(world.get_node("Pill")).states == ["differ"], "initial visual comparison"): return
	if not await check_layers(world.get_node("Crate").shapes[0]): return
	if not await check_handles(addon, scene): return
	if not await check_fit(addon, scene): return
	if not need(world.box3d_diagnostics().is_empty(), "final scene validates: " + str(world.box3d_diagnostics())): return
	get_editor_interface().save_scene_as("res://shapes-final.tscn", false)
	var file := FileAccess.open("res://shapes-expected.json", FileAccess.WRITE)
	file.store_string(world.box3d_definition_json())
	file.close()
	file = FileAccess.open("res://visuals-expected.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(load("res://visuals.gd").read(world)))
	file.close()
	print("BOX3D_SHAPES_EDITOR_OK")
	get_tree().quit()
