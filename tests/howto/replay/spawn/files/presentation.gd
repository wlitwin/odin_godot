extends Node

@export var status: Label
@export var coin: Node2D
@export var first_player: Node2D
@export var second_player: Node2D

# One mark per pool slot, made the first time the slot is reported.
var flags: Array[Polygon2D] = []

func _ready() -> void:
	var session = get_parent()
	if not session.has_signal(&"player_presented"):
		status.text = "Build the Odin scripts to play."
		return
	session.player_presented.connect(present_player)
	session.board_presented.connect(present_board)
	session.status_reported.connect(show_status)
	session.flag_presented.connect(present_flag)

func present_player(index: int, x: float, connected: bool) -> void:
	var player := first_player if index == 0 else second_player
	player.position.x = x
	player.visible = connected

func present_board(player: int, first_bag: int, second_bag: int, coin_visible: bool) -> void:
	coin.visible = coin_visible
	var who := "watching" if player == 0 else "player %d" % player
	status.text = "REPLAY STARTER · %s · bags %d / %d\nArrows move · Space takes the coin near the center" % [who, first_bag, second_bag]

func show_status(message: String) -> void:
	status.text = message

func present_flag(slot: int, x: float, standing: bool) -> void:
	while flags.size() <= slot:
		var mark := Polygon2D.new()
		mark.polygon = PackedVector2Array([Vector2(-5, 10), Vector2(5, 10), Vector2(0, -16)])
		mark.color = Color(0.95, 0.85, 0.3)
		mark.position.y = first_player.position.y
		get_parent().add_child(mark)
		flags.append(mark)
	flags[slot].position.x = x
	flags[slot].visible = standing
