class_name ActionViewCameraTrap
extends TileAction

# Look through a camera trap's pictures. The mark over the trap itself says whether
# there is an animal left to find in them (CameraTrap.TrapMarker).


func _init() -> void:
	id = &"view_camera_trap"
	icon = preload("res://assets/sprites/UX/icons/polaroid.tres")
	group = &""
	reaches_own_cell = true


func _applies(ctx: ActionContext) -> bool:
	return ctx.tile_interaction != null and ctx.occupant() is CameraTrap


func execute(ctx: ActionContext) -> void:
	ctx.tile_interaction.view_camera_trap(ctx.occupant() as CameraTrap)
