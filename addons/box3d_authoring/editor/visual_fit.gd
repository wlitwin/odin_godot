@tool
class_name Box3DEditorVisualFit
extends RefCounted

# Compares a body's box, sphere and capsule shapes with its BoxMesh, SphereMesh
# and CapsuleMesh visuals and fits one to the other on request. Nothing is kept
# in step automatically, so a visual and a shape may differ on purpose.
#
# Shapes pair with visuals in order: the first primitive shape slot with the
# first primitive visual below the body in Scene tree order, and so on. Visuals
# below another body or World, below a top-level node, or below a plain Node do
# not follow this body and are not considered.

const TOLERANCE := 0.0001
const MESHES := {"box": "BoxMesh", "sphere": "SphereMesh", "capsule": "CapsuleMesh"}

static func _kind(shape: Box3DShape3D) -> String:
	if shape is Box3DBoxShape3D: return "box"
	if shape is Box3DSphereShape3D: return "sphere"
	if shape is Box3DCapsuleShape3D: return "capsule"
	return ""

static func _mesh_kind(mesh: Mesh) -> String:
	if mesh is BoxMesh: return "box"
	if mesh is SphereMesh: return "sphere"
	if mesh is CapsuleMesh: return "capsule"
	return ""

static func visuals(body: Box3DBody3D) -> Array[MeshInstance3D]:
	var result: Array[MeshInstance3D] = []
	var pending: Array[Node] = []
	for i in range(body.get_child_count() - 1, -1, -1): pending.append(body.get_child(i))
	while not pending.is_empty() and result.size() <= Box3DAuthoringData.MAX_SHAPES:
		var node: Node = pending.pop_back()
		if not node is Node3D or node.top_level or node is Box3DBody3D or node is Box3DWorld3D: continue
		if node is MeshInstance3D and not _mesh_kind(node.mesh).is_empty(): result.append(node)
		for i in range(node.get_child_count() - 1, -1, -1): pending.append(node.get_child(i))
	return result

static func pairs(body: Box3DBody3D) -> Dictionary:
	var slots: Array[int] = []
	for slot in range(body.shapes.size()):
		if not _kind(body.shapes[slot]).is_empty(): slots.append(slot)
	var found := visuals(body)
	if slots.is_empty() and found.is_empty(): return {"ok": false, "message": ""}
	if slots.size() != found.size():
		return {"ok": false, "message": "Fitting pairs each box, sphere or capsule shape with a BoxMesh, SphereMesh or CapsuleMesh visual below the body, in order. This body has %d such shapes and %d such visuals." % [slots.size(), found.size()]}
	var result: Array = []
	for i in range(slots.size()):
		var kind := _kind(body.shapes[slots[i]])
		if _mesh_kind(found[i].mesh) != kind:
			return {"ok": false, "message": "Shape %d is a %s, so visual '%s' needs a %s to pair with it." % [slots[i] + 1, kind, found[i].name, MESHES[kind]]}
		result.append({"slot": slots[i], "shape": body.shapes[slots[i]], "visual": found[i], "kind": kind})
	return {"ok": true, "pairs": result}

# The visual's transform in the body frame, split into a rigid part and a
# positive per-axis scale. Skewed or mirrored transforms cannot be compared.
static func _placement(node: Node3D, body: Box3DBody3D) -> Dictionary:
	var value := Transform3D.IDENTITY
	var current: Node = node
	while current != body:
		if not current is Node3D or current.top_level: return {"error": "'%s' does not follow the body's transform." % node.name}
		value = current.transform * value
		current = current.get_parent()
	return _split(value, node.name)

static func _split(value: Transform3D, label: String) -> Dictionary:
	var scale := value.basis.get_scale()
	if not value.is_finite() or value.basis.determinant() <= 0.0 or scale.x <= 0.0 or scale.y <= 0.0 or scale.z <= 0.0:
		return {"error": "'%s' has a mirrored, flat or non-finite transform." % label}
	var rotation := value.basis.orthonormalized()
	if not (rotation * Basis.from_scale(scale)).is_equal_approx(value.basis):
		return {"error": "'%s' has a skewed transform." % label}
	return {"rotation": rotation, "origin": value.origin, "scale": scale}

static func _uniform(scale: Vector3) -> bool:
	return is_equal_approx(scale.x, scale.y) and is_equal_approx(scale.x, scale.z)

# Geometry in the body frame. Boxes: origin, rotation, half. Spheres: origin,
# radius. Capsules: a, b, radius.
static func shape_geometry(shape: Box3DShape3D) -> Dictionary:
	var pose := shape.local_pose
	var s := shape.scale
	if not Box3DAuthoringData.rigid(pose) or not s.is_finite() or s.x <= 0.0 or s.y <= 0.0 or s.z <= 0.0:
		return {"error": "Shape %s needs a rigid local pose and positive scale." % shape.stable_key}
	if shape is Box3DBoxShape3D: return {"origin": pose.origin, "rotation": pose.basis, "half": shape.half_extents * s}
	if not _uniform(s): return {"error": "Sphere and capsule shapes need a uniform scale."}
	if shape is Box3DSphereShape3D: return {"origin": pose * (shape.center * s), "radius": shape.radius * s.x}
	return {"a": pose * (shape.centers_a * s), "b": pose * (shape.centers_b * s), "radius": shape.radius * s.x}

static func visual_geometry(visual: MeshInstance3D, body: Box3DBody3D) -> Dictionary:
	var placement := _placement(visual, body)
	if placement.has("error"): return placement
	var scale: Vector3 = placement.scale
	var frame := Transform3D(placement.rotation * Basis.from_scale(scale), placement.origin)
	var mesh := visual.mesh
	if mesh is BoxMesh: return {"origin": placement.origin, "rotation": placement.rotation, "half": mesh.size * 0.5 * scale}
	if not _uniform(scale): return {"error": "'%s' needs a uniform scale to be a sphere or capsule." % visual.name}
	if mesh is SphereMesh:
		if mesh.is_hemisphere or not is_equal_approx(mesh.height, mesh.radius * 2.0):
			return {"error": "'%s' is not a whole sphere: its height must be twice its radius." % visual.name}
		return {"origin": placement.origin, "radius": mesh.radius * scale.x}
	var reach: float = mesh.height * 0.5 - mesh.radius
	if reach <= 0.0: return {"error": "'%s' has no straight section: its height must exceed twice its radius." % visual.name}
	return {"a": frame * Vector3(0, -reach, 0), "b": frame * Vector3(0, reach, 0), "radius": mesh.radius * scale.x}

static func _near(a: Vector3, b: Vector3) -> bool:
	return a.distance_to(b) <= TOLERANCE

static func _corners(geometry: Dictionary) -> Array[Vector3]:
	var result: Array[Vector3] = []
	for i in 8:
		var corner := Vector3(geometry.half.x if i & 1 else -geometry.half.x, geometry.half.y if i & 2 else -geometry.half.y, geometry.half.z if i & 4 else -geometry.half.z)
		result.append(geometry.origin + geometry.rotation * corner)
	return result

static func matches(first: Dictionary, second: Dictionary) -> bool:
	if first.has("half"):
		var remaining := _corners(second)
		for corner in _corners(first):
			var index := remaining.find_custom(func(other: Vector3) -> bool: return _near(corner, other))
			if index < 0: return false
			remaining.remove_at(index)
		return true
	if absf(first.radius - second.radius) > TOLERANCE: return false
	if first.has("origin"): return _near(first.origin, second.origin)
	return (_near(first.a, second.a) and _near(first.b, second.b)) or (_near(first.a, second.b) and _near(first.b, second.a))

# One status per pair: "match", "differ", or an error message.
static func compare(body: Box3DBody3D) -> Dictionary:
	var found := pairs(body)
	if not found.ok: return found
	var states: Array = []
	for pair in found.pairs:
		var shape := shape_geometry(pair.shape)
		var visual := visual_geometry(pair.visual, body)
		var state := "match"
		if shape.has("error"): state = shape.error
		elif visual.has("error"): state = visual.error
		elif not matches(shape, visual): state = "differ"
		states.append(state)
	found["states"] = states
	return found

static func _fail(message: String) -> Dictionary:
	return {"ok": false, "error": message}

static func plan_fit_shapes(body: Box3DBody3D, root: Node) -> Dictionary:
	if not Box3DEditorIdentity.editable(body, root): return _fail("Edit the body's source scene or enable Editable Children first.")
	var found := pairs(body)
	if not found.ok: return _fail(found.message if not found.message.is_empty() else "This body has no box, sphere or capsule shape with a matching visual.")
	var plan := Box3DEditorIdentity._plan("Fit Box3D shapes to visuals", root)
	for pair in found.pairs:
		var shape: Box3DShape3D = pair.shape
		var current := shape_geometry(shape)
		if current.has("error"): return _fail(current.error)
		var visual := visual_geometry(pair.visual, body)
		if visual.has("error"): return _fail(visual.error)
		var s := shape.scale
		if shape is Box3DBoxShape3D:
			Box3DEditorIdentity._change(plan, shape, &"local_pose", Transform3D(visual.rotation, visual.origin))
			Box3DEditorIdentity._change(plan, shape, &"half_extents", visual.half / s)
		elif shape is Box3DSphereShape3D:
			Box3DEditorIdentity._change(plan, shape, &"center", (shape.local_pose.affine_inverse() * visual.origin) / s)
			Box3DEditorIdentity._change(plan, shape, &"radius", visual.radius / s.x)
		else:
			var a: Vector3 = visual.a
			var b: Vector3 = visual.b
			# Keep end A at the end it is nearer to, so the shape does not flip.
			if (current.b - current.a).dot(b - a) < 0.0:
				var swap := a
				a = b
				b = swap
			var inverse := shape.local_pose.affine_inverse()
			Box3DEditorIdentity._change(plan, shape, &"centers_a", (inverse * a) / s)
			Box3DEditorIdentity._change(plan, shape, &"centers_b", (inverse * b) / s)
			Box3DEditorIdentity._change(plan, shape, &"radius", visual.radius / s.x)
	return plan

# The visual keeps its own scale; its mesh size and its placement change.
static func plan_fit_visuals(body: Box3DBody3D, root: Node) -> Dictionary:
	var found := pairs(body)
	if not found.ok: return _fail(found.message if not found.message.is_empty() else "This body has no box, sphere or capsule shape with a matching visual.")
	var plan := Box3DEditorIdentity._plan("Fit Box3D visuals to shapes", root)
	for pair in found.pairs:
		var visual: MeshInstance3D = pair.visual
		if not Box3DEditorIdentity.editable(visual, root): return _fail("Edit the source scene of visual '%s' or enable Editable Children first." % visual.name)
		var shape := shape_geometry(pair.shape)
		if shape.has("error"): return _fail(shape.error)
		var placement := _placement(visual, body)
		if placement.has("error"): return _fail(placement.error)
		var scale: Vector3 = placement.scale
		var target := Transform3D(Basis(placement.rotation) * Basis.from_scale(scale), placement.origin)
		var mesh := visual.mesh
		if mesh is BoxMesh:
			target = Transform3D(shape.rotation * Basis.from_scale(scale), shape.origin)
			Box3DEditorIdentity._change(plan, mesh, &"size", shape.half * 2.0 / scale)
		elif not _uniform(scale):
			return _fail("'%s' needs a uniform scale to be a sphere or capsule." % visual.name)
		elif mesh is SphereMesh:
			target.origin = shape.origin
			Box3DEditorIdentity._change(plan, mesh, &"radius", shape.radius / scale.x)
			Box3DEditorIdentity._change(plan, mesh, &"height", shape.radius * 2.0 / scale.x)
			Box3DEditorIdentity._change(plan, mesh, &"is_hemisphere", false)
		else:
			var axis: Vector3 = (shape.b - shape.a).normalized()
			var up: Vector3 = target.basis.y.normalized()
			var turn := Basis.IDENTITY
			if up.dot(axis) < 1.0 - TOLERANCE:
				var pivot := up.cross(axis)
				turn = Basis(pivot.normalized(), up.angle_to(axis)) if pivot.length() > TOLERANCE else Basis(_perpendicular(up), PI)
			target = Transform3D(turn * target.basis, (shape.a + shape.b) * 0.5)
			Box3DEditorIdentity._change(plan, mesh, &"radius", shape.radius / scale.x)
			Box3DEditorIdentity._change(plan, mesh, &"height", (shape.a.distance_to(shape.b) + shape.radius * 2.0) / scale.x)
		var parent := Transform3D.IDENTITY
		if visual.get_parent() != body:
			var above := _placement(visual.get_parent(), body)
			if above.has("error"): return _fail(above.error)
			parent = Transform3D(above.rotation * Basis.from_scale(above.scale), above.origin)
		var local := parent.affine_inverse() * target
		if _split(local, visual.name).has("error"): return _fail("Visual '%s' cannot match the shape below its parent's transform." % visual.name)
		Box3DEditorIdentity._change(plan, visual, &"transform", local)
	return plan

static func _perpendicular(direction: Vector3) -> Vector3:
	var other := Vector3.UP if absf(direction.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
	return direction.cross(other).normalized()
