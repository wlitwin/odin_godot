extends Node

@export var status: Label
@export var coin: Node2D
@export var first_player: Node2D
@export var second_player: Node2D

# The menu and the Leave button, made the first time the game reports whether
# the menu should show.
var menu: VBoxContainer = null
var leave: Button = null

func _ready() -> void:
	var session = get_parent()
	if not session.has_signal(&"player_presented"):
		status.text = "Build the Odin scripts to play."
		return
	session.player_presented.connect(present_player)
	session.board_presented.connect(present_board)
	session.status_reported.connect(show_status)
	session.menu_presented.connect(present_menu)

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

func present_menu(showing: bool) -> void:
	var session := get_parent()
	if menu == null:
		menu = VBoxContainer.new()
		menu.name = "Menu"
		menu.position = Vector2(240, 90)
		var host := Button.new()
		host.name = "Host"
		host.text = "Host"
		host.pressed.connect(func() -> void: session.host())
		var address := LineEdit.new()
		address.name = "Address"
		address.text = "127.0.0.1"
		var join := Button.new()
		join.name = "Join"
		join.text = "Join"
		join.pressed.connect(func() -> void: session.join(address.text))
		menu.add_child(host)
		menu.add_child(address)
		menu.add_child(join)
		session.add_child(menu)
		leave = Button.new()
		leave.name = "Leave"
		leave.text = "Leave"
		leave.position = Vector2(560, 20)
		leave.pressed.connect(func() -> void: session.leave())
		session.add_child(leave)
	menu.visible = showing
	leave.visible = not showing
	if showing:
		first_player.visible = false
		second_player.visible = false
