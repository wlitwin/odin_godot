extends Node

@export var status: Label
@export var coin: Node2D
@export var first_player: Node2D
@export var second_player: Node2D

# The ball's mark, made the first time the game reports the ball.
var ball: Polygon2D = null

func _ready() -> void:
	var session = get_parent()
	if not session.has_signal(&"player_presented"):
		status.text = "Build the Odin scripts to play."
		return
	session.player_presented.connect(present_player)
	session.board_presented.connect(present_board)
	session.status_reported.connect(show_status)
	session.ball_presented.connect(present_ball)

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

func present_ball(x: float) -> void:
	if ball == null:
		ball = Polygon2D.new()
		ball.name = "Ball"
		ball.polygon = PackedVector2Array([Vector2(0, -8), Vector2(8, 0), Vector2(0, 8), Vector2(-8, 0)])
		ball.color = Color(1, 0.6, 0.2)
		ball.position.y = first_player.position.y
		get_parent().add_child(ball)
	ball.position.x = x
