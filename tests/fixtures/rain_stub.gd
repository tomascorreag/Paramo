extends Node

# Stands in for DayNightSceneController: joins its group, reports rain, and records the
# climate scale pushed at it.

var intensity: float = 0.0
var received_scale: float = -1.0


func _ready() -> void:
	add_to_group(&"day_night_controller")


func get_rain_current_intensity() -> float:
	return intensity


func set_rain_probability_scale(scale: float) -> void:
	received_scale = scale
