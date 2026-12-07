extends "res://howto_driver_base.gd"

# The chest starts with three gems and a key. Both squares walk to it and ask
# for items every half second until it is empty. Between them they end up with
# exactly three gems and one key, and every window shows the same bags and an
# empty chest. The guest arrives after the host has taken its first gem.

const CHEST := Vector2(320, 180)
var asked_at := -10000

func chest_text() -> String:
	var chests := nodes_with_script("chest.odin")
	return "?" if chests.is_empty() else (chests[0].get_node("Contents") as Label).text

func bag_texts() -> Array[String]:
	var texts: Array[String] = []
	for player in nodes_with_script("player.odin"):
		texts.append((player.get_node("Bag") as Label).text)
	texts.sort()
	return texts

func count_in(texts: Array[String], item: String) -> int:
	var total := 0
	for text in texts:
		for part in text.split(", ", false):
			if part == item:
				total += 1
			elif part.begins_with(item + " x"):
				total += int(part.trim_prefix(item + " x"))
	return total

func step(now_ms: int) -> bool:
	if not playing() or nodes_with_script("chest.odin").is_empty():
		return false
	if chest_text() == "gem x3, key":
		say("CHEST_FULL_AT_START")
	var bags := bag_texts()
	if role == "host" and not said("TOOK_FIRST_GEM"):
		if walk_to(CHEST + Vector2(-20, 0)) and now_ms - asked_at > 500:
			asked_at = now_ms
			tap("use")
		if bags.has("gem"):
			say("TOOK_FIRST_GEM")
		return false
	if bags.size() < 2:
		return false
	if role == "guest" and chest_text() == "gem x2, key" and bags.has("gem"):
		say("SAW_STATE_AT_JOIN")
	if chest_text() != "":
		var side := Vector2(-20, 0) if role == "host" else Vector2(20, 0)
		if walk_to(CHEST + side) and now_ms - asked_at > 500:
			asked_at = now_ms
			tap("use")
		return false
	if count_in(bags, "gem") == 3 and count_in(bags, "key") == 1:
		say("ALL_ITEMS_ACCOUNTED_FOR bags=" + " | ".join(bags))
	return _said.keys().any(func(key): return str(key).begins_with("ALL_ITEMS"))
