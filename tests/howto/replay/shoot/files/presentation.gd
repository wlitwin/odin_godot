extends Node

@export var status: Label
@export var coin: Node2D
@export var first_player: Node2D
@export var second_player: Node2D

# One mark per pool slot, made the first time the slot is reported.
var bullets: Array[Polygon2D] = []
var hits := [0, 0]

func _ready() -> void:
	var session = get_parent()
	if not session.has_signal(&"player_presented"):
		status.text = "Build the Odin scripts to play."
		return
	session.player_presented.connect(present_player)
	session.board_presented.connect(present_board)
	session.status_reported.connect(show_status)
	session.bullet_presented.connect(present_bullet)
	session.hits_presented.connect(present_hits)

func present_player(index: int, x: float, connected: bool) -> void:
	var player := first_player if index == 0 else second_player
	player.position.x = x
	player.visible = connected

func present_board(player: int, first_bag: int, second_bag: int, coin_visible: bool) -> void:
	coin.visible = coin_visible
	var who := "watching" if player == 0 else "player %d" % player
	status.text = "REPLAY STARTER · %s · bags %d / %d · hit %d / %d\nArrows move · Space takes the coin near the center · X fires" % [who, first_bag, second_bag, hits[0], hits[1]]

func show_status(message: String) -> void:
	status.text = message

func present_bullet(slot: int, x: float, flying: bool) -> void:
	while bullets.size() <= slot:
		var mark := Polygon2D.new()
		mark.polygon = PackedVector2Array([Vector2(-3, -3), Vector2(3, -3), Vector2(3, 3), Vector2(-3, 3)])
		mark.color = Color(1, 1, 1)
		mark.position.y = first_player.position.y
		get_parent().add_child(mark)
		bullets.append(mark)
	bullets[slot].position.x = x
	bullets[slot].visible = flying

func present_hits(first: int, second: int) -> void:
	hits = [first, second]
