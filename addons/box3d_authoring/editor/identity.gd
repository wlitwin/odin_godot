@tool
class_name Box3DEditorIdentity
extends RefCounted

static func kind(object: Object) -> String:
	if object is Box3DWorld3D: return "world"
	if object is Box3DBody3D: return "body"
	if object is Box3DJoint3D: return "joint"
	if object is Box3DCharacterMover3D: return "character"
	if object is Box3DShape3D: return "shape"
	return ""

static func world_of(node: Node) -> Box3DWorld3D:
	while node != null:
		if node is Box3DWorld3D: return node
		node = node.get_parent()
	return null

static func editable(node: Node, root: Node) -> bool:
	if root == null or not (node == root or root.is_ancestor_of(node)): return false
	if node == root: return true
	var owner := node.owner
	while owner != null and owner != root:
		if not root.is_editable_instance(owner): return false
		owner = owner.owner
	return owner == root

static func _nodes(root: Node, stop_at_worlds := false) -> Array[Node]:
	var result: Array[Node] = []
	var pending: Array[Node] = [root]
	while not pending.is_empty():
		var node: Node = pending.pop_back()
		if stop_at_worlds and node != root and node is Box3DWorld3D: continue
		result.append(node)
		if result.size() > 4096: return []
		var children := node.get_children()
		for i in range(children.size() - 1, -1, -1): pending.append(children[i])
	return result

static func _fail(message: String) -> Dictionary:
	return {"ok": false, "error": message}

static func _plan(label: String, root: Node, context: Object = null) -> Dictionary:
	return {"ok": true, "label": label, "root": root, "context": root if context == null else context, "changes": []}

static func _change(plan: Dictionary, object: Object, property: StringName, value: Variant) -> void:
	if object.get(property) != value:
		var old: Variant = object.get(property)
		if old is Array: old = old.duplicate()
		plan.changes.append({"object": object, "property": property, "old": old, "new": value})

static func plan_rekey(target: Object, requested: String, root: Node) -> Dictionary:
	var target_kind := kind(target)
	if target_kind.is_empty(): return _fail("Select a Box3D World, body, joint, character, or shape.")
	var errors: Array = []
	Box3DAuthoringData.key(requested, "stable_key", errors)
	if not errors.is_empty(): return _fail(errors[0].message)
	if target is Node and not editable(target, root):
		return _fail("Edit this object's source scene or enable Editable Children on its instance first.")
	var old: String = target.stable_key
	var plan := _plan("Change Box3D ID", root, target if target is Resource else root)
	if requested == old: return plan
	var scope: Array[Node] = []
	if target is Box3DWorld3D or target is Box3DShape3D:
		if root != null: scope = _nodes(root)
	else:
		var world := world_of(target)
		# A reusable body/group scene may be authored before it is placed in
		# a World. Its local references still form a valid editing scope.
		scope = _nodes(world if world != null else root, true)
	if root != null and scope.is_empty(): return _fail("The authoring scene exceeds 4096 nodes.")
	var old_matches := 0
	for node in scope:
		if target is Box3DShape3D:
			if node is Box3DBody3D:
				for shape in node.shapes:
					if shape != null and shape != target and shape.stable_key == requested:
						return _fail("That shape ID is already in use. Share its Resource instead of giving a different Resource the same ID.")
		elif kind(node) == target_kind:
			if node != target and node.stable_key == requested: return _fail("That ID is already in use by another " + target_kind + ".")
			if node.stable_key == old: old_matches += 1
	if target is Box3DBody3D and not old.is_empty() and old_matches != 1:
		return _fail("Multiple bodies have this ID, so references to it are ambiguous. Delete the extra copies, then duplicate the body again with Ctrl+D; new copies get their own IDs.")
	_change(plan, target, &"stable_key", requested)
	if target is Box3DBody3D and not old.is_empty():
		for node in scope:
			var fields: Array[StringName] = []
			if node is Box3DJoint3D: fields = [&"body_a", &"body_b"]
			elif node is Box3DCharacterMover3D: fields = [&"exclude_body"]
			for field in fields:
				if node.get(field) == old:
					if not editable(node, root): return _fail("An incoming reference belongs to an uneditable scene instance. Edit its source or enable Editable Children first.")
					_change(plan, node, field, requested)
	return plan

static func plan_duplicate_shape(body: Box3DBody3D, index: int, root: Node) -> Dictionary:
	if not editable(body, root): return _fail("Edit the body's source scene or enable Editable Children first.")
	if index < 0 or index >= body.shapes.size() or body.shapes[index] == null:
		return _fail("Choose an existing shape slot to duplicate.")
	var shape: Box3DShape3D = body.shapes[index].duplicate(false)
	shape.stable_key = Box3DIdentityKey.fresh("shape")
	var shapes: Array[Box3DShape3D] = body.shapes.duplicate()
	shapes.insert(index + 1, shape)
	var plan := _plan("Duplicate Box3D shape", root)
	_change(plan, body, &"shapes", shapes)
	return plan

# The namespace an ID must be unique in: Worlds across the edited scene, and
# bodies, joints and characters within their World (or the scene root when a
# reusable component is authored without one).
static func _scope(node: Node, root: Node) -> Node:
	if node is Box3DWorld3D: return root
	var world := world_of(node)
	return world if world != null else root

static func _scope_keys(used: Dictionary, node: Node, root: Node) -> Dictionary:
	var scope := _scope(node, root)
	if not used.has(scope): used[scope] = {}
	var object_kind := kind(node)
	if not used[scope].has(object_kind): used[scope][object_kind] = {}
	return used[scope][object_kind]

# Nodes that just entered the edited scene through an edit (Godot's Duplicate,
# paste, or another instance of the same scene) and repeat an ID already used in
# their namespace are copies. Each copy gets a new ID; the node that was already
# there keeps its ID and every reference to it. Joint and character references
# follow a copied body only when it was copied in the same edit. Copied Worlds
# start a new namespace, so their contents keep their IDs. Local-to-scene shapes
# become private to the copies, still shared among the copies of one edit.
# Copies inside closed scene instances cannot store new IDs; they are returned
# in "closed" instead of being changed.
static func plan_copies(entered: Array, root: Node) -> Dictionary:
	var plan := _plan("Give copied Box3D objects new IDs", root)
	plan["closed"] = []
	if root == null: return plan
	var copies: Dictionary = {}
	for node in entered:
		if not is_instance_valid(node) or not node is Node or kind(node).is_empty(): continue
		if node.is_queued_for_deletion() or node.owner == null or not root.is_ancestor_of(node): continue
		copies[node] = true
	if copies.is_empty(): return plan
	var all := _nodes(root)
	if all.is_empty(): return _fail("The authoring scene exceeds 4096 nodes; copied Box3D objects keep their IDs.")
	var used: Dictionary = {}
	var users: Dictionary = {}
	for node in all:
		if copies.has(node) or node.is_queued_for_deletion() or kind(node).is_empty(): continue
		_scope_keys(used, node, root)[node.stable_key] = true
		if node is Box3DBody3D:
			for shape in node.shapes:
				if shape != null: users[shape] = true
	var renamed: Dictionary = {}
	for node in all:
		if not copies.has(node): continue
		var keys := _scope_keys(used, node, root)
		var key: String = node.stable_key
		if key.is_empty() or not keys.has(key):
			keys[key] = true
			continue
		if not editable(node, root):
			plan.closed.append(node)
			continue
		var value := _fresh_unused(kind(node), keys)
		_change(plan, node, &"stable_key", value)
		if node is Box3DBody3D:
			var scope := _scope(node, root)
			if not renamed.has(scope): renamed[scope] = {}
			# Two copies of one body in the same edit leave references alone.
			renamed[scope][key] = "" if renamed[scope].has(key) else value
	var private_shapes: Dictionary = {}
	for node in all:
		if not copies.has(node) or not editable(node, root): continue
		var scope := _scope(node, root)
		var fields: Array[StringName] = []
		if node is Box3DJoint3D: fields = [&"body_a", &"body_b"]
		elif node is Box3DCharacterMover3D: fields = [&"exclude_body"]
		for field in fields:
			var target: String = renamed.get(scope, {}).get(node.get(field), "")
			if not target.is_empty(): _change(plan, node, field, target)
		if node is Box3DBody3D:
			if not private_shapes.has(scope): private_shapes[scope] = {}
			var made: Dictionary = private_shapes[scope]
			var shapes: Array[Box3DShape3D] = []
			for shape in node.shapes:
				if shape == null or not shape.resource_local_to_scene or not users.has(shape):
					shapes.append(shape)
					continue
				if not made.has(shape):
					var private_shape: Box3DShape3D = shape.duplicate(false)
					# A copied World is a new namespace, so its shapes keep their IDs.
					if not copies.has(scope): private_shape.stable_key = Box3DIdentityKey.fresh("shape")
					made[shape] = private_shape
				shapes.append(made[shape])
			_change(plan, node, &"shapes", shapes)
	return plan

static func _fresh_unused(prefix: String, used: Dictionary) -> String:
	var value := Box3DIdentityKey.fresh(prefix)
	while used.has(value): value = Box3DIdentityKey.fresh(prefix)
	used[value] = true
	return value

# Applies a plan for objects that are new to the scene. Their new values become
# part of the copies themselves, so undoing the edit that created them removes
# them and redoing it restores them with the same IDs.
static func apply_copies(plan: Dictionary) -> void:
	for change in plan.changes:
		if is_instance_valid(change.object): change.object.set(change.property, change.new)
	var action := Box3DEditorIdentityAction.new()
	action.changes = plan.changes
	action.scene_root = plan.root
	action.refresh()

static func apply_plan(plan: Dictionary, history: EditorUndoRedoManager) -> Dictionary:
	if not plan.get("ok", false): return plan
	for change in plan.changes:
		if not is_instance_valid(change.object) or change.object.get(change.property) != change.old:
			return _fail("The object changed while this operation was being prepared. Try again.")
	if plan.changes.is_empty(): return {"ok": true, "changed": false}
	var action := Box3DEditorIdentityAction.new()
	action.changes = plan.changes
	action.scene_root = plan.root
	history.create_action(plan.label, UndoRedo.MERGE_DISABLE, plan.context)
	# Native property operations mark external Resources edited, so normal
	# editor saves persist their IDs as well as the scene's changes.
	for change in plan.changes:
		history.add_do_property(change.object, change.property, change.new)
		history.add_undo_property(change.object, change.property, change.old)
	history.add_do_method(action, "refresh")
	history.add_undo_method(action, "refresh")
	history.commit_action()
	return {"ok": true, "changed": true}
