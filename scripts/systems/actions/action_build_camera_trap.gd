class_name ActionBuildCameraTrap
extends TileAction

# Stand a camera trap on a walkable cell. One click, one cell: it has no
# endpoint to aim at, so it places like a plant rather than through
# TraversalPlacementController.


func _init() -> void:
	id = &"build_camera_trap"
	icon = preload("res://assets/sprites/UX/icons/camera_trap.tres")
	group = &"build"
	unlock_id = CameraTrap.KIND


func _applies(ctx: ActionContext) -> bool:
	return ctx.can_place_here(true)


func execute(ctx: ActionContext) -> void:
	ctx.tile_interaction.place_camera_trap(ctx.cell)
