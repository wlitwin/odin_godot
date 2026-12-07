extends Node

@export var status: Label
@export var coin: Node2D
@export var first_player: Node2D
@export var second_player: Node2D

var winner := 0

func _ready() -> void:
	var session = get_parent()
	if not session.has_signal(&"player_presented"):
		status.text = "Build the Odin scripts to play."
		return
	session.player_presented.connect(present_player)
	session.board_presented.connect(present_board)
	session.winner_presented.connect(present_winner)
	session.status_reported.connect(show_status)

func present_player(index: int, x: float, connected: bool) -> void:
	var player := first_player if index == 0 else second_player
	player.position.x = x
	player.visible = connected

func present_board(player: int, first_bag: int, second_bag: int, coin_visible: bool) -> void:
	coin.visible = coin_visible
	var who := "watching" if player == 0 else "player %d" % player
	var result := "first to 3 wins" if winner == 0 else "player %d wins" % winner
	status.text = "COINS · %s · bags %d / %d · %s\nArrows move · Space takes the coin · G gives one away" % [who, first_bag, second_bag, result]

func present_winner(player: int) -> void:
	winner = player

func show_status(message: String) -> void:
	status.text = message
