extends Node2D

@export var first_color := Color(0.25, 0.75, 1.0)
@export var second_color := Color(1.0, 0.5, 0.25)
@export var rise := 20.0
@export var final_scale := 3.0

func present_pickup(seat: int, progress: float) -> void:
	var t := clampf(progress, 0.0, 1.0)
	var tint := first_color if seat == 1 else second_color
	tint.a *= 1.0 - t
	$Spark.position.y = -rise * t
	$Spark.scale = Vector2.ONE * lerpf(1.0, final_scale, t)
	$Spark.modulate = tint
