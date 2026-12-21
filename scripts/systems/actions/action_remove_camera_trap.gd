class_name ActionRemoveCameraTrap
extends TileAction

# Take a camera trap down, and its pictures with it.


func _init() -> void:
	id = &"remove_camera_trap"
	icon = preload("res://assets/sprites/UX/icons/trash.tres")
	group = &""


func _applies(ctx: ActionContext) -> bool:
	return ctx.tile_interaction != null and ActionViewCameraTrap.trap_at(ctx) != null


# Same reach as viewing it, the camera's own cell included.
func _range_ok(target: Vector2i, standing: Vector2i) -> bool:
	var d: Vector2i = target - standing
	return maxi(absi(d.x), absi(d.y)) <= 1


func execute(ctx: ActionContext) -> void:
	ctx.tile_interaction.remove_camera_trap(ctx.cell)
