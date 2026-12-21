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
	if ctx.tile == null or not ctx.tile.walkable or ctx.tile_interaction == null:
		return false
	if ctx.pathfinder == null or ctx.pathfinder.grid() == null:
		return true
	# Ground cover yields to a placement, anything else holds its cell (the same
	# rule as ActionPlantSpecies).
	var occ: Node2D = ctx.pathfinder.grid().occupant_at(ctx.cell)
	return occ == null or (
			occ.has_method(&"is_displaceable") and bool(occ.call(&"is_displaceable")))


func execute(ctx: ActionContext) -> void:
	ctx.tile_interaction.place_camera_trap(ctx.cell)
