class_name ActionViewCameraTrap
extends TileAction

# Look through a camera trap's pictures. The glyphs are inspect's: a magnifier,
# gold while there is something in it the player has not seen. The two never
# meet on one cell (inspect wants a plant there, this wants a camera).

const _ICON_SEEN: Texture2D = preload("res://assets/sprites/UX/icons/magnifying_glass.tres")
const _ICON_NEW: Texture2D = preload("res://assets/sprites/UX/icons/magnifying_glass_new.tres")


func _init() -> void:
	id = &"view_camera_trap"
	icon = _ICON_SEEN
	group = &""


static func trap_at(ctx: ActionContext) -> CameraTrap:
	if ctx == null or ctx.pathfinder == null or ctx.pathfinder.grid() == null:
		return null
	return ctx.pathfinder.grid().occupant_at(ctx.cell) as CameraTrap


func _applies(ctx: ActionContext) -> bool:
	return ctx.tile_interaction != null and trap_at(ctx) != null


# From the camera's own cell too: it does not block, so the player can be on it.
func _range_ok(target: Vector2i, standing: Vector2i) -> bool:
	var d: Vector2i = target - standing
	return maxi(absi(d.x), absi(d.y)) <= 1


func icon_for(ctx: ActionContext) -> Texture2D:
	var trap := trap_at(ctx)
	return _ICON_NEW if trap != null and trap.unseen_count() > 0 else _ICON_SEEN


func execute(ctx: ActionContext) -> void:
	ctx.tile_interaction.view_camera_trap(ctx.cell)
