@tool
class_name Box3DVisualFitControl
extends VBoxContainer

# Shows whether a body's box, sphere and capsule shapes match its primitive
# visuals and offers to fit either one to the other. The plugin refreshes it
# after every edit, undo and redo.
var controller: EditorPlugin
var target: WeakRef
var status := Label.new()
var fit_shape := Button.new()
var fit_visual := Button.new()

func _init(owner: EditorPlugin = null, body: Box3DBody3D = null) -> void:
	controller = owner
	target = weakref(body)
	add_to_group("box3d_visual_fit")
	var title := Label.new()
	title.text = "Visual and collision size"
	add_child(title)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(status)
	var row := HBoxContainer.new()
	fit_shape.text = "Fit shape to visual"
	fit_shape.tooltip_text = "Resize and place each box, sphere or capsule shape to match its visual. Shapes shared with other bodies change for them too."
	fit_visual.text = "Fit visual to shape"
	fit_visual.tooltip_text = "Resize each visual's mesh and place the visual to match its shape. Meshes shared with other visuals change for them too."
	for button in [fit_shape, fit_visual]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(button)
	add_child(row)
	fit_shape.pressed.connect(func(): _fit(true))
	fit_visual.pressed.connect(func(): _fit(false))
	refresh()

func body() -> Box3DBody3D:
	return target.get_ref() as Box3DBody3D if target != null else null

func refresh() -> void:
	var edited := body()
	if edited == null:
		hide()
		return
	var report := Box3DEditorVisualFit.compare(edited)
	if not report.ok:
		visible = not report.message.is_empty()
		status.text = report.message
		fit_shape.hide()
		fit_visual.hide()
		return
	show()
	fit_shape.show()
	fit_visual.show()
	var lines: PackedStringArray = []
	var differing := false
	var usable := true
	for i in range(report.pairs.size()):
		var pair: Dictionary = report.pairs[i]
		var state: String = report.states[i]
		var label := "Shape %d and visual '%s'" % [pair.slot + 1, pair.visual.name]
		if state == "match": lines.append(label + " match.")
		elif state == "differ":
			differing = true
			lines.append(label + " differ.")
		else:
			usable = false
			lines.append(label + ": " + state)
	status.text = "\n".join(lines)
	fit_shape.disabled = not usable or not differing
	fit_visual.disabled = not usable or not differing

func _fit(shapes: bool) -> void:
	var edited := body()
	if edited == null or not is_instance_valid(controller): return
	var result: Dictionary = controller.fit_shapes_to_visuals(edited) if shapes else controller.fit_visuals_to_shapes(edited)
	if not result.get("ok", false): status.text = String(result.get("error", "Fitting failed."))
	else: refresh()
