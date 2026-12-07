extends "res://howto_driver_base.gd"

# Both windows ask for the flag at the same moment (when the act creates the
# file GO_FILE). The host's own request is applied at once. The guest's
# window shows the flag in the guest's color within a few frames, long before
# an answer could have crossed 120 ms of latency each way, and then shows the
# host's color and the hint when the host refuses.

const HOST_COLOR := Color(0.3, 0.7, 0.9, 1)  # player 1
const GUEST_COLOR := Color(0.5, 0.9, 0.4, 1) # player 2
var asked_at := -1

func flag_color() -> Color:
	var flags := nodes_with_script("flag.odin")
	return Color.BLACK if flags.is_empty() else (flags[0].get_node("Skin") as Polygon2D).color

func step(now_ms: int) -> bool:
	if not playing() or nodes_with_script("flag.odin").is_empty() or nodes_with_script("player.odin").size() < 2:
		return false
	say("SEES_THE_FLAG")
	if asked_at < 0:
		if FileAccess.file_exists(OS.get_environment("GO_FILE")):
			asked_at = now_ms
			tap("use")
		return false
	var color := flag_color()
	if role == "host":
		if color.is_equal_approx(GUEST_COLOR):
			say("SHOWED_THE_GUEST_COLOR_FAIL")
		if color.is_equal_approx(HOST_COLOR):
			say("HOLDS_THE_FLAG")
		return said("HOLDS_THE_FLAG") and now_ms - asked_at > 1500
	if color.is_equal_approx(GUEST_COLOR) and now_ms - asked_at < 100:
		say("SHOWED_OWN_COLOR_AT_ONCE")
	if said("SHOWED_OWN_COLOR_AT_ONCE") and color.is_equal_approx(HOST_COLOR):
		say("PUT_BACK_TO_THE_HOST")
	if (game.get_node("Hint") as Label).text == "Someone else was faster":
		say("TOLD_WHY")
	return said("PUT_BACK_TO_THE_HOST") and said("TOLD_WHY")
