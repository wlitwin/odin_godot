@tool
extends Node
var root: Window
var owner_script: Script
var source: String
var node: Node
func fail(message):
	push_error("INSTANCE_RELOAD_FAIL: "+message)
	get_tree().quit(1)
func _ready():
	root=get_tree().root
	call_deferred("run")
func create_node() -> Node:
	var result := Node.new()
	result.set_script(owner_script)
	root.add_child(result)
	return result
# Fixture edits must change the source; a missing anchor fails the check.
func edited(text: String, anchor: String, replacement: String) -> String:
	if text.count(anchor)!=1:
		fail("fixture anchor not found exactly once: "+anchor.c_escape())
		return ""
	return text.replace(anchor,replacement)
func update_source(text: String, script: Script = owner_script):
	var file := FileAccess.open(script.resource_path,FileAccess.WRITE)
	file.store_string(text)
	file.close()
	script.source_code=text
	script.reload(true)
# Reads the weak reference in its own call frame, so the strong reference it returns is
# released before the caller continues.
func alive(reference: WeakRef) -> bool:
	return reference.get_ref()!=null
func holds(holder: Object, property: String, reference: WeakRef) -> bool:
	return holder.get(property)==reference.get_ref()
# A layout change migrates an instance that owns no state. The reference a resource
# export holds follows the export into the new layout, and the reference of an export
# the new layout no longer has is released.
func migrate_resources() -> bool:
	var slot_script: Script = load("res://scripts/slot.odin")
	var slot_source := FileAccess.get_file_as_string("res://scripts/slot.odin")
	var slot := Node.new()
	slot.set_script(slot_script)
	root.add_child(slot)
	var kept := Resource.new()
	var dropped := Resource.new()
	var kept_reference: WeakRef = weakref(kept)
	var dropped_reference: WeakRef = weakref(dropped)
	slot.set("kept",kept)
	slot.set("dropped",dropped)
	kept=null
	dropped=null
	if not alive(kept_reference) or not alive(dropped_reference):
		fail("resource exports did not keep their resources alive")
		return false
	var relayout := edited(slot_source,"return 1\n} // SLOT_VERSION","return 2\n} // SLOT_VERSION")
	if relayout=="": return false
	relayout=edited(relayout,"    dropped: gd.Resource `gd:\"export\"`, // DROPPED_EXPORT\n","    padding: i64,\n")
	if relayout=="": return false
	relayout=edited(relayout,"    kept:    gd.Resource `gd:\"export\"`,\n","    first:   i64,\n    kept:    gd.Resource `gd:\"export\"`,\n")
	if relayout=="": return false
	update_source(relayout,slot_script)
	var deadline := Time.get_ticks_msec()+60000
	while slot.version()!=2:
		if Time.get_ticks_msec()>deadline:
			fail("layout change did not migrate the live instance")
			return false
		await get_tree().process_frame
	if not alive(kept_reference) or not holds(slot,"kept",kept_reference):
		fail("migration lost the resource of an export that survived")
		return false
	if alive(dropped_reference):
		fail("migration kept the resource of a removed export alive")
		return false
	slot.free()
	if alive(kept_reference):
		fail("a migrated resource outlived its instance")
		return false
	return true
func wait_live(version: int) -> bool:
	var deadline := Time.get_ticks_msec()+60000
	while Time.get_ticks_msec()<deadline:
		await get_tree().process_frame
		if node.version()==version: return true
	return false
func wait_candidate(version: int) -> Node:
	var deadline := Time.get_ticks_msec()+60000
	while Time.get_ticks_msec()<deadline:
		await get_tree().create_timer(0.2).timeout
		var candidate := create_node()
		if candidate.version()==version: return candidate
		candidate.set("left",0)
		candidate.free()
	return null
func run():
	owner_script=load("res://scripts/owner.odin")
	source=FileAccess.get_file_as_string("res://scripts/owner.odin")
	node=create_node()
	if node.value()!=1122:
		fail("initial state")
		return
	var body_only := edited(source,"return 1\n} // BODY_VERSION","return 2\n} // BODY_VERSION")
	if body_only=="": return
	update_source(body_only)
	if not await wait_live(2) or node.value()!=1122:
		fail("body-only reload lost state")
		return
	print("INSTANCE_SAME_LAYOUT_PRESERVED")
	var relayout := edited(source,"return 1\n} // BODY_VERSION","return 3\n} // BODY_VERSION")
	if relayout=="": return
	relayout=edited(relayout,"left, right: i64","right, left: i64")
	if relayout=="": return
	update_source(relayout)
	var candidate = await wait_candidate(3)
	if candidate==null or node.version()!=2 or node.value()!=1122 or candidate.value()!=1122:
		fail("owned private-layout pinning")
		return
	candidate.free()
	node.free()
	print("INSTANCE_PRIVATE_LAYOUT_PINNED")
	if not await migrate_resources(): return
	print("INSTANCE_MIGRATED_RESOURCES_FOLLOW")
	# Core must not finalize a deletion that native Godot vetoes.
	EditorInterface.open_scene_from_path("res://guard.tscn")
	for ignored in 8: await get_tree().process_frame
	var guard := EditorInterface.get_edited_scene_root()
	var before: int = guard.count()
	print("EXPECTED_EDITED_ROOT_VETO_BEGIN")
	guard.free()
	print("EXPECTED_EDITED_ROOT_VETO_END")
	if not is_instance_valid(guard) or guard.count()!=before or not guard.has_node("Child"):
		fail("edited scene root veto destroyed state")
		return
	print("INSTANCE_NATIVE_VETO_PRESERVED")
	print("INSTANCE_RELOAD_OK")
	get_tree().quit()
