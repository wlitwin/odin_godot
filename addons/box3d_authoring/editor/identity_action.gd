@tool
class_name Box3DEditorIdentityAction
extends RefCounted

# UndoRedo retains RefCounted method targets. Actions remain usable after the
# plugin is disabled; no history operation calls back into the plugin itself.
var changes: Array = []
var scene_root: Node

func refresh() -> void:
	for change in changes:
		if not is_instance_valid(change.object): continue
		if change.object is Resource:
			change.object.emit_changed()
		change.object.notify_property_list_changed()
	if is_instance_valid(scene_root):
		_refresh(scene_root)

func _refresh(node: Node) -> void:
	if node is Box3DWorld3D or node is Box3DBody3D or node is Box3DJoint3D or node is Box3DCharacterMover3D:
		node.update_configuration_warnings()
		node.update_gizmos()
	for child in node.get_children():
		_refresh(child)
