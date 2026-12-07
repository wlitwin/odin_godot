extends "res://howto_driver_base.gd"

# The host plants a flag where it stands, walks on and plants another. Both
# windows show two flags at those places. Five seconds after each was
# planted it is gone again, in both windows.

const FIRST := 150
const SECOND := 300
var planted := 0
var asked_at := -10000

# The x of every flag mark that is showing, in order.
func flags_showing() -> Array[int]:
	var places: Array[int] = []
	for node in game.get_children():
		if node is Polygon2D and node.name.begins_with("@") and (node as Polygon2D).visible:
			places.append(int(round((node as Polygon2D).position.x)))
	places.sort()
	return places

func step(now_ms: int) -> bool:
	if not ready():
		return false
	var showing := flags_showing()
	# A flag stands where its player was on the tick the request was applied,
	# which can be a step of movement away from where the walk ended.
	if showing.size() == 2 and absi(showing[0] - FIRST) <= 6 and absi(showing[1] - SECOND) <= 6:
		say("TWO_FLAGS")
		print(role.to_upper(), "_FLAGS_AT ", showing)
	if said("TWO_FLAGS") and showing.is_empty():
		say("FLAGS_GONE")
	if role == "host" and planted < 2:
		if walk_to(FIRST if planted == 0 else SECOND) and now_ms - asked_at > 500:
			asked_at = now_ms
			planted += 1
			game.call("plant")
		return false
	return said("TWO_FLAGS") and said("FLAGS_GONE")
