extends "res://howto_driver_base.gd"

# The host walks level with the guest, faces right and fires. Both windows see
# a bullet fly to the right, the guest's hit count go to 1 and the bullet
# disappear. The guest then fires back to the left and hits the host.

const HOST_STAND := Vector2(200, 240)
var fired_at := -10000
var seen_x := -1.0

func hits_shown_at(place: Vector2) -> int:
	for player in nodes_with_script("player.odin"):
		if (player as Node2D).position.distance_to(place) < 3.0:
			return int((player.get_node("Hits") as Label).text)
	return -1

func watch_bullets() -> void:
	var bullets := nodes_with_script("bullet.odin")
	if bullets.is_empty():
		if said("SAW_BULLET_MOVE"):
			say("BULLET_GONE")
		return
	var x := (bullets[0] as Node2D).position.x
	if seen_x >= 0.0 and abs(x - seen_x) > 20.0:
		say("SAW_BULLET_MOVE")
	if seen_x < 0.0:
		seen_x = x

func fire_once_a_second(now_ms: int, toward: String) -> void:
	if now_ms - fired_at > 1000:
		fired_at = now_ms
		tap(toward)
		tap("fire")

func step(now_ms: int) -> bool:
	if not playing() or nodes_with_script("player.odin").size() < 2:
		return false
	watch_bullets()
	var guest_hits := hits_shown_at(Vector2(480, 240))
	var host_hits := hits_shown_at(HOST_STAND)
	if role == "host":
		if not said("IN_PLACE"):
			if walk_to(HOST_STAND):
				say("IN_PLACE")
			return false
		if guest_hits < 1:
			fire_once_a_second(now_ms, "move_right")
		else:
			say("HIT_THE_GUEST")
		if host_hits >= 1:
			say("WAS_HIT")
		return said("HIT_THE_GUEST") and said("WAS_HIT") and said("BULLET_GONE")
	if guest_hits >= 1:
		say("WAS_HIT")
		if host_hits < 1:
			fire_once_a_second(now_ms, "move_left")
	if host_hits >= 1:
		say("HIT_THE_HOST")
	return said("WAS_HIT") and said("HIT_THE_HOST") and said("BULLET_GONE")
