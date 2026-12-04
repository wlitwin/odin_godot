@tool
class_name Box3DEditorShapeHandles
extends RefCounted

# Viewport handles for the shapes of the selected body. They edit the shape
# Resources directly, like the Inspector does, so a Resource shared by several
# bodies changes for all of them. Positions are in the body's local frame.
#
# A handle id packs the shape slot and the handle: slot * PER_SLOT + handle.
const PER_SLOT := 16
const MOVE := 0
const BOX_FACES := 1 # six faces: 1 + axis * 2 + (0 for the + face, 1 for the - face)
const RADIUS := 7
const END_A := 8
const END_B := 9
const MIN_SIZE := 0.0005 # smallest half extent, radius or capsule half length
const CENTER_CLEARANCE := 0.001
const AXES := ["X", "Y", "Z"]

static func _usable(shape: Box3DShape3D) -> bool:
	if shape == null or not Box3DAuthoringData.rigid(shape.local_pose): return false
	return shape.scale.is_finite() and shape.scale.x > 0.0 and shape.scale.y > 0.0 and shape.scale.z > 0.0

static func _uniform(scale: Vector3) -> bool:
	return is_equal_approx(scale.x, scale.y) and is_equal_approx(scale.x, scale.z)

static func _perpendicular(direction: Vector3) -> Vector3:
	var other := Vector3.UP if absf(direction.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
	return direction.cross(other).normalized()

# A capsule in its shape's scaled frame: endpoints, unit direction and radius.
static func _capsule(centers_a: Vector3, centers_b: Vector3, radius: float, scale: Vector3) -> Dictionary:
	var a := centers_a * scale
	var b := centers_b * scale
	if not _uniform(scale) or radius <= 0.0 or a.distance_to(b) <= 0.0: return {}
	return {"a": a, "b": b, "direction": (b - a).normalized(), "radius": radius * scale.x}

# The point the position handle sits on, in the shape's scaled frame.
static func _center(shape: Box3DShape3D) -> Vector3:
	if shape is Box3DSphereShape3D: return shape.center * shape.scale
	if shape is Box3DCapsuleShape3D: return (shape.centers_a + shape.centers_b) * 0.5 * shape.scale
	return Vector3.ZERO

static func handles(body: Box3DBody3D) -> Dictionary:
	var points := PackedVector3Array()
	var ids := PackedInt32Array()
	for slot in range(mini(body.shapes.size(), Box3DAuthoringData.MAX_SHAPES)):
		var shape: Box3DShape3D = body.shapes[slot]
		if not _usable(shape): continue
		var pose := shape.local_pose
		var base := slot * PER_SLOT
		if shape is Box3DBoxShape3D:
			var half: Vector3 = shape.half_extents * shape.scale
			if half.is_finite() and half.x > 0.0 and half.y > 0.0 and half.z > 0.0:
				for axis in 3:
					for side in 2:
						var point := Vector3.ZERO
						point[axis] = half[axis] if side == 0 else -half[axis]
						points.append(pose * point)
						ids.append(base + BOX_FACES + axis * 2 + side)
		elif shape is Box3DSphereShape3D:
			if _uniform(shape.scale) and shape.radius > 0.0:
				points.append(pose * (_center(shape) + Vector3(shape.radius * shape.scale.x, 0, 0)))
				ids.append(base + RADIUS)
		elif shape is Box3DCapsuleShape3D:
			var capsule := _capsule(shape.centers_a, shape.centers_b, shape.radius, shape.scale)
			if not capsule.is_empty():
				var middle: Vector3 = (capsule.a + capsule.b) * 0.5
				points.append(pose * (middle + _perpendicular(capsule.direction) * capsule.radius))
				ids.append(base + RADIUS)
				points.append(pose * (capsule.a - capsule.direction * capsule.radius))
				ids.append(base + END_A)
				points.append(pose * (capsule.b + capsule.direction * capsule.radius))
				ids.append(base + END_B)
		# A shape centered on the body's origin has no position handle there, so
		# clicks on the body's pivot still select and move the body.
		var center := pose * _center(shape)
		if center.length() > CENTER_CLEARANCE:
			points.append(center)
			ids.append(base + MOVE)
	return {"points": points, "ids": ids}

static func handle_name(id: int) -> String:
	var handle := id % PER_SLOT
	var label := "Shape %d" % (id / PER_SLOT + 1)
	if handle == MOVE: return label + " position"
	if handle == RADIUS: return label + " radius"
	if handle == END_A: return label + " end A"
	if handle == END_B: return label + " end B"
	var face := handle - BOX_FACES
	return label + " size " + AXES[face / 2] + ("+" if face % 2 == 0 else "-")

static func shape_for(body: Box3DBody3D, id: int) -> Box3DShape3D:
	var slot := id / PER_SLOT
	if body == null or slot < 0 or slot >= body.shapes.size(): return null
	return body.shapes[slot]

static func properties(shape: Box3DShape3D) -> PackedStringArray:
	if shape is Box3DBoxShape3D: return ["local_pose", "half_extents"]
	if shape is Box3DSphereShape3D: return ["local_pose", "radius"]
	if shape is Box3DCapsuleShape3D: return ["local_pose", "radius", "centers_a", "centers_b"]
	return ["local_pose"]

# Values the drag starts from, so every step is computed from the same state
# and a cancelled drag restores it exactly.
static func snapshot(body: Box3DBody3D, id: int) -> Dictionary:
	var shape := shape_for(body, id)
	if not _usable(shape): return {}
	var values := {}
	for property in properties(shape): values[property] = shape.get(property)
	return {"shape": shape, "values": values}

# Closest point on the line origin + t * direction to a ray; returns t, or NAN
# when the two are parallel.
static func _line_parameter(origin: Vector3, direction: Vector3, ray_origin: Vector3, ray_direction: Vector3) -> float:
	var w := origin - ray_origin
	var b := direction.dot(ray_direction)
	var c := ray_direction.dot(ray_direction)
	var denominator := direction.dot(direction) * c - b * b
	if absf(denominator) <= 0.000001: return NAN
	return (b * ray_direction.dot(w) - c * direction.dot(w)) / denominator

# New property values for dragging handle `id` to `screen`. Box faces and
# capsule ends move one side and keep the opposite side in place; `symmetric`
# (Godot's Alt modifier) grows both sides about the center instead.
static func drag(body: Box3DBody3D, id: int, camera: Camera3D, screen: Vector2, restore: Dictionary, symmetric: bool) -> Dictionary:
	if restore.is_empty() or not is_instance_valid(camera) or not body.is_inside_tree() or not screen.is_finite(): return {}
	var shape: Box3DShape3D = restore.shape
	var values: Dictionary = restore.values
	var pose: Transform3D = values["local_pose"]
	var body_frame := body.global_transform
	var to_shape := (body_frame * pose).affine_inverse()
	var ray_origin := to_shape * camera.project_ray_origin(screen)
	var ray_direction := (to_shape.basis * camera.project_ray_normal(screen)).normalized()
	if not ray_origin.is_finite() or not ray_direction.is_finite(): return {}
	var handle := id % PER_SLOT
	var result := {}
	if handle == MOVE:
		var center := pose * _center(shape)
		var hit: Variant = Plane(camera.global_transform.basis.z.normalized(), body_frame * center).intersects_ray(camera.project_ray_origin(screen), camera.project_ray_normal(screen))
		if hit == null: return {}
		var moved := pose
		moved.origin += body_frame.affine_inverse() * (hit as Vector3) - center
		result["local_pose"] = moved
	elif shape is Box3DBoxShape3D and handle >= BOX_FACES and handle < BOX_FACES + 6:
		var axis := (handle - BOX_FACES) / 2
		var positive := (handle - BOX_FACES) % 2 == 0
		var unit := Vector3.ZERO
		unit[axis] = 1.0
		var t := _line_parameter(Vector3.ZERO, unit, ray_origin, ray_direction)
		if is_nan(t): return {}
		var half: Vector3 = values["half_extents"]
		var high: float = half[axis] * shape.scale[axis]
		var low: float = -high
		if symmetric:
			high = maxf(t if positive else -t, MIN_SIZE)
			low = -high
		elif positive:
			high = maxf(t, low + 2.0 * MIN_SIZE)
		else:
			low = minf(t, high - 2.0 * MIN_SIZE)
		half[axis] = (high - low) * 0.5 / shape.scale[axis]
		var offset := Vector3.ZERO
		offset[axis] = (high + low) * 0.5
		var moved := pose
		moved.origin = pose * offset
		result["half_extents"] = half
		result["local_pose"] = moved
	elif shape is Box3DSphereShape3D and handle == RADIUS:
		var t := _line_parameter(_center(shape), Vector3.RIGHT, ray_origin, ray_direction)
		if is_nan(t): return {}
		result["radius"] = maxf(t, MIN_SIZE) / shape.scale.x
	elif shape is Box3DCapsuleShape3D and handle in [RADIUS, END_A, END_B]:
		var capsule := _capsule(values["centers_a"], values["centers_b"], values["radius"], shape.scale)
		if capsule.is_empty(): return {}
		var direction: Vector3 = capsule.direction
		var a: Vector3 = capsule.a
		var b: Vector3 = capsule.b
		var middle := (a + b) * 0.5
		var half_length: float = a.distance_to(middle)
		if handle == RADIUS:
			var t := _line_parameter(middle, _perpendicular(direction), ray_origin, ray_direction)
			if is_nan(t): return {}
			result["radius"] = maxf(t, MIN_SIZE) / shape.scale.x
		else:
			var t := _line_parameter(middle, direction if handle == END_B else -direction, ray_origin, ray_direction)
			if is_nan(t): return {}
			var reach: float = t - capsule.radius
			if symmetric:
				reach = maxf(reach, MIN_SIZE)
				a = middle - direction * reach
				b = middle + direction * reach
			elif handle == END_B:
				b = a + direction * maxf(half_length + reach, 2.0 * MIN_SIZE)
			else:
				a = b - direction * maxf(half_length + reach, 2.0 * MIN_SIZE)
			result["centers_a"] = a / shape.scale
			result["centers_b"] = b / shape.scale
	for value in result.values():
		if value is float and not is_finite(value): return {}
		if (value is Vector3 or value is Transform3D) and not value.is_finite(): return {}
	return result

static func apply(shape: Box3DShape3D, values: Dictionary) -> void:
	for property in values: shape.set(property, values[property])

# One undo action for the whole drag; a cancelled drag restores the start.
static func commit(body: Box3DBody3D, restore: Dictionary, cancel: bool, history: EditorUndoRedoManager, root: Node) -> void:
	var shape: Box3DShape3D = restore.shape
	if cancel:
		apply(shape, restore.values)
		return
	var action := Box3DEditorIdentityAction.new()
	action.scene_root = root
	for property in restore.values:
		if shape.get(property) != restore.values[property]:
			action.changes.append({"object": shape, "property": property, "old": restore.values[property], "new": shape.get(property)})
	if action.changes.is_empty(): return
	history.create_action("Change Box3D shape", UndoRedo.MERGE_DISABLE, body)
	for change in action.changes:
		history.add_do_property(change.object, change.property, change.new)
		history.add_undo_property(change.object, change.property, change.old)
	history.add_do_method(action, "refresh")
	history.add_undo_method(action, "refresh")
	history.commit_action(false)
	action.refresh()
