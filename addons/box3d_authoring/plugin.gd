@tool
extends EditorPlugin

var services: Box3DEditorServices
var inspector: Box3DAuthoringInspectorPlugin
var gizmos: Box3DAuthoringGizmoPlugin
var importer: Box3DAuthoringArtifactImporter
var _preview_history: UndoRedo
# Authoring nodes that entered the edited scene this frame, checked for copied
# IDs once the edit that added them has finished.
var _entered: Array[Node] = []
var _scene_entered := false
var _copies_queued := false
# Copied scene instances whose repeated IDs wait for Editable Children.
var _closed_copies: Array[WeakRef] = []
var _setup_elapsed: float = 0.0
var _tools_ready: bool = false
func _enter_tree() -> void:
	services=Box3DEditorServices.new(self)
	inspector=Box3DAuthoringInspectorPlugin.new(self);gizmos=Box3DAuthoringGizmoPlugin.new(services,self);importer=Box3DAuthoringArtifactImporter.new(services)
	add_inspector_plugin(inspector);add_node_3d_gizmo_plugin(gizmos);add_import_plugin(importer)
	add_tool_menu_item("Box3D: setup and status",_install)
	add_to_group("box3d_authoring_editor_plugin")
	get_editor_interface().get_inspector().property_edited.connect(_property_edited)
	get_undo_redo().version_changed.connect(_refresh_previews)
	get_tree().tree_changed.connect(_invalidate_previews)
	get_tree().node_added.connect(_node_added)
	scene_changed.connect(_preview_scene_changed)
	call_deferred("_refresh_previews")
func _exit_tree() -> void:
	get_editor_interface().get_inspector().property_edited.disconnect(_property_edited)
	get_undo_redo().version_changed.disconnect(_refresh_previews)
	get_tree().tree_changed.disconnect(_invalidate_previews)
	get_tree().node_added.disconnect(_node_added)
	scene_changed.disconnect(_preview_scene_changed)
	if is_instance_valid(_preview_history) and _preview_history.version_changed.is_connected(_refresh_previews):
		_preview_history.version_changed.disconnect(_refresh_previews)
	_preview_history=null
	remove_tool_menu_item("Box3D: setup and status")
	_entered.clear()
	_closed_copies.clear()
	remove_import_plugin(importer);remove_node_3d_gizmo_plugin(gizmos);remove_inspector_plugin(inspector)
	if services!=null:services.dispose()
	importer=null;gizmos=null;inspector=null;services=null
	remove_from_group("box3d_authoring_editor_plugin")
func _process(delta: float) -> void:
	_setup_elapsed += delta
	if _setup_elapsed < 1.0 or services == null: return
	_setup_elapsed = 0.0
	var ready := services.available()
	if ready != _tools_ready:
		_tools_ready = ready
		_refresh_previews()
	if ready and not services.pending_imports.is_empty():
		var paths := services.pending_imports.duplicate()
		services.pending_imports.clear()
		get_editor_interface().get_resource_filesystem().call_deferred("reimport_files", paths)
func _install() -> void:
	var dialog := AcceptDialog.new()
	dialog.title = "Box3D setup"
	dialog.add_child(Box3DSetupControl.new(self))
	get_editor_interface().get_base_control().add_child(dialog)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered(Vector2i(540, 220))

func rekey_object(object: Object, key: String) -> Dictionary:
	var plan := Box3DEditorIdentity.plan_rekey(object, key, get_editor_interface().get_edited_scene_root())
	return Box3DEditorIdentity.apply_plan(plan, get_undo_redo())

# Godot's Duplicate, paste and instancing add nodes whose stored IDs repeat
# the originals'. Opening, switching or reloading a scene adds its root as well;
# those IDs are the saved ones and are left alone.
func _node_added(node: Node) -> void:
	if node == get_editor_interface().get_edited_scene_root(): _scene_entered = true
	elif not Box3DEditorIdentity.kind(node).is_empty(): _entered.append(node)
	else: return
	if not _copies_queued:
		_copies_queued = true
		call_deferred("_check_copies")

func _check_copies() -> void:
	_copies_queued = false
	var nodes := _entered.duplicate()
	_entered.clear()
	var opened := _scene_entered
	_scene_entered = false
	if not opened: give_copies_new_ids(nodes)

func give_copies_new_ids(nodes: Array) -> Dictionary:
	var root := get_editor_interface().get_edited_scene_root()
	var plan := Box3DEditorIdentity.plan_copies(nodes, root)
	if not plan.get("ok", false):
		push_warning("Box3D: " + String(plan.error))
		return plan
	Box3DEditorIdentity.apply_copies(plan)
	var instances: Array[Node] = []
	for node in plan.closed:
		var instance: Node = node.owner
		while instance.owner != root and instance.owner != null: instance = instance.owner
		if not instances.has(instance): instances.append(instance)
	for instance in instances:
		_closed_copies.append(weakref(instance))
		push_warning("Box3D: '%s' repeats IDs that are already used in its World. Enable Editable Children on it to give its copies new IDs." % root.get_path_to(instance))
	return plan

# Gives the copies inside an instance new IDs once Editable Children is on.
func _check_closed_copies() -> void:
	if _closed_copies.is_empty(): return
	var root := get_editor_interface().get_edited_scene_root()
	var waiting: Array[WeakRef] = []
	var ready: Array[Node] = []
	for reference in _closed_copies:
		var instance: Node = reference.get_ref()
		if instance == null or root == null or not root.is_ancestor_of(instance): continue
		if root.is_editable_instance(instance): ready.append(instance)
		else: waiting.append(reference)
	_closed_copies = waiting
	for instance in ready: give_copies_new_ids(Box3DEditorIdentity._nodes(instance))

func fit_shapes_to_visuals(body: Box3DBody3D) -> Dictionary:
	return Box3DEditorIdentity.apply_plan(Box3DEditorVisualFit.plan_fit_shapes(body, get_editor_interface().get_edited_scene_root()), get_undo_redo())

func fit_visuals_to_shapes(body: Box3DBody3D) -> Dictionary:
	return Box3DEditorIdentity.apply_plan(Box3DEditorVisualFit.plan_fit_visuals(body, get_editor_interface().get_edited_scene_root()), get_undo_redo())

func duplicate_shape(body: Box3DBody3D, index: int) -> Dictionary:
	var plan := Box3DEditorIdentity.plan_duplicate_shape(body, index, get_editor_interface().get_edited_scene_root())
	return Box3DEditorIdentity.apply_plan(plan, get_undo_redo())

func _property_edited(_property: StringName) -> void:
	_refresh_previews()
func _invalidate_previews() -> void:
	if gizmos!=null:gizmos.invalidate()
func _preview_scene_changed(_root: Node) -> void:
	_refresh_previews()
func _refresh_previews() -> void:
	_invalidate_previews()
	if is_inside_tree():
		_check_closed_copies()
		get_tree().call_group("box3d_visual_fit", "refresh")
	var root:=get_editor_interface().get_edited_scene_root()
	if root==null:
		if is_instance_valid(_preview_history) and _preview_history.version_changed.is_connected(_refresh_previews):
			_preview_history.version_changed.disconnect(_refresh_previews)
		_preview_history=null
		return
	var history:=get_undo_redo().get_history_undo_redo(get_undo_redo().get_object_history_id(root))
	if history!=_preview_history:
		if is_instance_valid(_preview_history) and _preview_history.version_changed.is_connected(_refresh_previews):
			_preview_history.version_changed.disconnect(_refresh_previews)
		_preview_history=history
		if history!=null:history.version_changed.connect(_refresh_previews)
	for node in Box3DEditorIdentity._nodes(root):
		if node is Box3DWorld3D or node is Box3DBody3D or node is Box3DJoint3D or node is Box3DCharacterMover3D:
			node.update_configuration_warnings()
			node.update_gizmos()
func world_of(object: Object) -> Box3DWorld3D:
	var current: Node=object as Node
	while current!=null:
		if current is Box3DWorld3D:return current
		current=current.get_parent()
	return null
func inspect_object(object: Object) -> Dictionary:
	if object is Box3DBakeArtifact:return object.inspect_with(services)
	var world: Box3DWorld3D=world_of(object)
	if world!=null:
		var errors: Array=world.box3d_diagnostics()
		if not errors.is_empty():return {"ok":false,"diagnostics":errors}
		return services.inspect_definition(world.box3d_definition())
	if object is Box3DShape3D:
		var temporary:=Box3DWorld3D.new();temporary.stable_key="resource.preview"
		var body:=Box3DBody3D.new();body.stable_key="preview.body";body.shapes.append(object);temporary.add_child(body)
		var errors: Array=temporary.box3d_diagnostics();var definition: Dictionary=temporary.box3d_definition();temporary.free()
		return {"ok":false,"diagnostics":errors} if not errors.is_empty() else services.inspect_definition(definition)
	if object is Box3DCharacterConfig3D:
		var errors: Array=[];var config: Dictionary=object.box3d_character_config("config",errors);return {"ok":errors.is_empty(),"diagnostics":errors,"configuration":config}
	if object is Box3DJointSettings3D:
		for kind in ["pin","hinge","slider","spherical","distance","motor","weld","wheel"]:
			if object.accepts_kind(kind):
				var errors: Array=[];var settings: Dictionary=object.definition(kind,"settings",errors);return {"ok":errors.is_empty(),"diagnostics":errors,"settings":settings}
	return {"ok":false,"diagnostic":{"error":"Select an authoring object or containing World."}}
func _dialog(filter: String,callback: Callable) -> void:
	var dialog:=EditorFileDialog.new();dialog.access=EditorFileDialog.ACCESS_RESOURCES;dialog.file_mode=EditorFileDialog.FILE_MODE_SAVE_FILE;dialog.add_filter(filter)
	get_editor_interface().get_base_control().add_child(dialog);dialog.file_selected.connect(callback);dialog.file_selected.connect(func(_path: String):dialog.queue_free());dialog.canceled.connect(func():dialog.queue_free());dialog.popup_centered_ratio(0.6)
func save_world_artifact(world: Box3DWorld3D,revision: String,output: Box3DResultView) -> void:
	var errors: Array=world.box3d_diagnostics()
	if not errors.is_empty():output.show_result({"ok":false,"diagnostics":errors});return
	var uri: String=world.scene_file_path if not world.scene_file_path.is_empty() else "unsaved://"+world.stable_key
	var result: Dictionary=services.bake_definition(world.box3d_definition(),uri,revision)
	output.show_result(result,"Physics world baked. Choose where to save it.")
	if not result.get("ok",false):return
	_dialog("*.b3authoring ; Box3D physics world",func(path: String):
		var file:=FileAccess.open(path,FileAccess.WRITE)
		if file==null:
			if is_instance_valid(output):output.message("Cannot write the physics world.")
			return
		file.store_buffer(Marshalls.base64_to_raw(result.artifact_base64));file.close();get_editor_interface().get_resource_filesystem().scan()
		if is_instance_valid(output):output.message("Saved physics world to " + path))
func save_mesh_resource(instance: MeshInstance3D,key: String,output: Box3DResultView) -> void:
	var body: Box3DBody3D=null;var current: Node=instance.get_parent()
	while current!=null:
		if current is Box3DBody3D:body=current;break
		current=current.get_parent()
	if body==null or body.body_type!=0 or body._sensor_body():output.message("Place the mesh below a Static Box3D body that is not a sensor.");return
	var transform: Transform3D=Transform3D.IDENTITY;current=instance
	while current!=body:
		if current is Node3D:
			if current.top_level:output.message("Turn off Top Level on the mesh source so it follows its body.");return
			transform=current.transform*transform
		current=current.get_parent()
	var result: Dictionary=Box3DEditorMeshBaker.bake_mesh(instance.mesh,key,transform,null,instance.scene_file_path,"1")
	if not result.get("ok",false):output.show_result(result);return
	_dialog("*.tres ; Box3D collision shape",func(path: String):
		var error := ResourceSaver.save(result.resource,path)
		if is_instance_valid(output):output.message("Saved collision shape to " + path if error == OK else "Cannot save collision shape: " + error_string(error)))
func editor_status() -> Dictionary:
	return {"inspector":inspector!=null,"gizmo":gizmos!=null,"importer":importer!=null,"tools_available":services!=null and services.available(),"inspector_panels":inspector.panel_count if inspector!=null else 0,"gizmo_redraws":gizmos.redraw_count if gizmos!=null else 0}
