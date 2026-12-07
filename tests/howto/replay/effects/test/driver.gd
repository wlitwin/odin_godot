extends "res://howto_driver_base.gd"

# The host walks into the left wall, then to the coin and takes it. Each
# window listens to its own audio players: a bump is the pickup sound played
# at 0.6 of its pitch. Both windows must hear one bump and one pickup, and
# leaning on the wall must not repeat the bump.

const COIN := 320
const WALL := 40
var bumps := 0
var pickups := 0
var sounding := {}
var at_wall_since := -1

# Count each audio player once per time it starts playing, by pitch.
func listen() -> void:
	for node in game.find_children("*", "AudioStreamPlayer", true, false):
		var player := node as AudioStreamPlayer
		var id := player.get_instance_id()
		if player.playing and not sounding.has(id):
			sounding[id] = true
			if absf(player.pitch_scale - 0.6) < 0.01:
				bumps += 1
				print(role.to_upper(), "_HEARD_BUMP ", bumps)
			else:
				pickups += 1
				print(role.to_upper(), "_HEARD_PICKUP ", pickups)
		elif not player.playing:
			sounding.erase(id)

func step(now_ms: int) -> bool:
	if not ready():
		return false
	listen()
	if role == "host" and not said("LEANED"):
		# Walk into the wall and keep pushing against it for a second.
		game.call("move", -1)
		if probe("x") == WALL:
			if at_wall_since < 0:
				at_wall_since = now_ms
			elif now_ms - at_wall_since > 1000:
				say("LEANED")
		return false
	if role == "host" and probe("bag1") == 0:
		if walk_to(COIN):
			game.call("take")
		return false
	if probe("bag1") == 1 and bumps > 0 and pickups > 0:
		say("HEARD_BOTH")
	return said("HEARD_BOTH")
