extends RefCounted

# Visual placement and mesh size as plain numbers, for the reload comparison.
static func read(world: Node) -> Dictionary:
	var result := {}
	for path in ["Crate/Visual", "Ball/Visual", "Pill/Group/Visual"]:
		var node: MeshInstance3D = world.get_node(path)
		var mesh := node.mesh
		var t := node.transform
		var numbers := [t.basis.x.x, t.basis.x.y, t.basis.x.z, t.basis.y.x, t.basis.y.y, t.basis.y.z, t.basis.z.x, t.basis.z.y, t.basis.z.z, t.origin.x, t.origin.y, t.origin.z]
		numbers.append_array([mesh.size.x, mesh.size.y, mesh.size.z] if mesh is BoxMesh else [mesh.radius, mesh.height])
		result[path] = numbers
	return result

# Text scenes store float properties with fewer digits than the editor keeps in
# memory, so reloaded numbers are compared within a small tolerance.
static func same(expected: Variant, actual: Variant) -> bool:
	if expected is float or expected is int:
		return (actual is float or actual is int) and absf(float(expected) - float(actual)) <= 0.00001 * maxf(1.0, absf(float(expected)))
	if expected is Array:
		if not actual is Array or actual.size() != expected.size(): return false
		for i in range(expected.size()):
			if not same(expected[i], actual[i]): return false
		return true
	if expected is Dictionary:
		if not actual is Dictionary or actual.size() != expected.size(): return false
		for key in expected:
			if not actual.has(key) or not same(expected[key], actual[key]): return false
		return true
	return expected == actual
