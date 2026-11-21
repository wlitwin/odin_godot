extends VBoxContainer

@onready var game = get_parent()

func _ready() -> void:
	$Buy.pressed.connect(func(): game.buy())

func _process(_dt: float) -> void:
	if not game.has_method("read") or game.read("ready", 0) != 1:
		$Stock.text = "Opening shop…"
		$Buy.disabled = true
		return
	var seat: int = game.read("seat", 0)
	var stock: int = game.read("stock", 0)
	$Stock.text = "Torches for sale: %d" % stock
	$Bag.text = "Your bag: %d gems · %d torches" % [game.read("gems", seat), game.read("torches", seat)]
	$Buy.disabled = stock == 0
