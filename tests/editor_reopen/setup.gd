extends SceneTree

# Run as `--editor --headless --script setup.gd` in a project without scripts. Invokes
# Project > Tools > Set Up Odin Scripts through the Tools menu item's callback, the same
# callable the menu runs, then reports what the project root holds.

const ITEM := "Set Up Odin Scripts"

func _initialize() -> void:
	run()

func find_item() -> Callable:
	for menu in root.find_children("*", "PopupMenu", true, false):
		var popup := menu as PopupMenu
		for i in popup.item_count:
			if popup.get_item_text(i) == ITEM:
				return popup.get_item_metadata(i)
	return Callable()

func run() -> void:
	var callback := Callable()
	for frame in 120:
		await process_frame
		callback = find_item()
		if callback.is_valid():
			break
	if not callback.is_valid():
		print("EDITOR_REOPEN_SETUP_FAIL: no '%s' item in the Tools menu" % ITEM)
		quit(1)
		return
	callback.call()
	var scripts := FileAccess.file_exists("res://scripts/hello.odin")
	var style := FileAccess.file_exists("res://odinfmt.json")
	if scripts and style:
		print("EDITOR_REOPEN_SETUP_OK")
	else:
		print("EDITOR_REOPEN_SETUP_FAIL: scripts=%s odinfmt.json=%s" % [scripts, style])
	quit(0 if scripts and style else 1)
