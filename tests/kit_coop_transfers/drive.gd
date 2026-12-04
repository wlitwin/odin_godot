extends SceneTree

var cave: Node
var role := OS.get_environment("ROLE")
var folder := OS.get_environment("TRANSFER_BARRIER")
var watching := false
var frames := 0
var chest_pending_visible := false
var deadline := Time.get_ticks_msec() + 45000

func mark(label: String) -> void:
	var f := FileAccess.open(folder.path_join(label), FileAccess.WRITE)
	f.store_line(label)
	f.close()

func seen(label: String) -> bool:
	return FileAccess.file_exists(folder.path_join(label))

func require(ok: bool, label: String) -> void:
	if not ok:
		push_error(role + ": " + label)
		quit(1)

func _process(_delta: float) -> bool:
	require(Time.get_ticks_msec() < deadline, "scenario deadline")
	if watching:
		frames += 1
		if role in ["a", "b"] and not chest_pending_visible:
			for label in cave.find_children("*", "Label", true, false):
				if label.is_visible_in_tree() and "Taking loot" in label.text:
					chest_pending_visible = true
					break
		require(cave.call("world_gems") == 9, "torn chest or wallet transfer")
		var hp := int(cave.call("transfer_read", "host_hp"))
		var bag := int(cave.call("transfer_read", "host_bag"))
		require((hp == 30 and bag == 3) or (hp != 30 and bag == 0), "torn paid revive")
	return false

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	cave = load("res://cave.tscn").instantiate()
	cave.set("revive_price", 3)
	root.add_child(cave)
	await process_frame
	cave.call("on_host" if role == "host" else "on_join")
	if role == "host":
		mark("listening")
		while int(cave.call("get_players")) != 3: await process_frame
		cave.call("on_start")
	while not bool(cave.call("world_ready")): await process_frame
	if role == "back":
		while int(cave.call("transfer_read", "host_hp")) != 30: await process_frame
		require(int(cave.call("transfer_read", "seat")) == int(OS.get_environment("OLD_SEAT")), "reclaimed seat")
		watching = true
		require(int(cave.call("transfer_read","till")) == 1, "shop settlement survived rejoin")
		require(int(cave.call("transfer_issue", false, 0)) > 0, "reconnected chest retry")
		require(int(cave.call("transfer_issue", true, 1)) > 0, "reconnected revive retry")
		await create_timer(0.8).timeout
		mark("back-checked")
	else:
		cave.call("walk_to", 295.0, 180.0)
		while int(cave.call("prompt_kind")) != 1: await process_frame
		mark(role + "-near")
		if role == "host":
			while not seen("a-near") or not seen("b-near"): await process_frame
			await create_timer(0.4).timeout
			require(bool(cave.call("transfer_boundaries")), "insufficient funds and full inventories must reject atomically")
			cave.call("transfer_setup", false)
		while int(cave.call("world_gems")) != 9: await process_frame
		watching = true
		mark(role + "-ready")
		while not (seen("a-ready") and seen("b-ready") and seen("host-ready")): await process_frame
		if role != "host":
			require(int(cave.call("transfer_issue", false, 0)) > 0, "contested chest request")
			require(int(cave.call("transfer_issue", false, 0)) > 0, "repeated chest request")
		while int(cave.call("transfer_read", "chest")) != 1: await process_frame
		if role != "host":
			require(chest_pending_visible, "local pending loot prompt before settlement")
		mark(role + "-looted")
		if role == "host":
			while not seen("a-looted") or not seen("b-looted"): await process_frame
			cave.call("transfer_setup", true)
		while int(cave.call("transfer_read", "host_hp")) != 0: await process_frame
		if role != "host":
			require(int(cave.call("transfer_issue", true, 1)) > 0, "contested revive request")
			require(int(cave.call("transfer_issue", true, 1)) > 0, "repeated revive request")
		while int(cave.call("transfer_read", "host_hp")) != 30: await process_frame
		mark(role + "-revived")
		while not (seen("host-revived") and seen("a-revived") and seen("b-revived")): await process_frame
		if role != "host": require(int(cave.call("buy_torch")) > 0, "purchase submitted")
		while int(cave.call("transfer_read","till")) != 1: await process_frame
		require(int(cave.call("transfer_read","chest")) == 2 and int(cave.call("chest_items")) == 0, "one torch sold at the accepted price")
		await create_timer(0.5).timeout
		print("TRANSFER_SEAT ", cave.call("transfer_read", "seat"))
		if role == "a":
			print("TRANSFER_OK ", role, " frames=", frames)
			quit()
			return
		while not seen("back-checked"): await process_frame
	# The intentional mid-match process departure above is already observed by
	# two continuing players. The remaining three now end their shared session.
	# Stop both sources of new packets before any survivor frees its transport.
	cave.set_process(false)
	multiplayer_poll = false
	mark(role + "-quiesced")
	while not (seen("back-quiesced") and seen("b-quiesced") and seen("host-quiesced")):
		await process_frame
	# Exercise the gap between physical ENet retirement and the next engine
	# roster update. Keep every process alive until the host observed the refusal.
	if role == "host":
		var api := cave.get_multiplayer()
		var recipients := api.get_peers()
		require(not recipients.is_empty(), "expected live remote player before retirement")
		var peer_id := int(recipients[0])
		var enet := api.multiplayer_peer as ENetMultiplayerPeer
		var endpoint := enet.get_peer(peer_id)
		require(endpoint != null and endpoint.is_active(), "expected physical ENet endpoint")
		endpoint.peer_disconnect_now(0)
		require(peer_id in api.get_peers(), "scene roster retirement gap was not exercised")
		require(int(cave.call("send_after_retirement", peer_id)) == ERR_UNAVAILABLE, "send to a retired endpoint")
		# A broadcast skips the retired endpoint; addressing it would log an
		# engine error, which run.py fails on.
		require(int(cave.call("broadcast_after_retirement")) == OK, "broadcast beside a retired endpoint")
		mark("retirement-checked")
	else:
		while not seen("retirement-checked"): await process_frame
	watching = false
	cave.queue_free()
	await process_frame
	await process_frame
	print("TRANSFER_OK ", role, " frames=", frames)
	quit()
