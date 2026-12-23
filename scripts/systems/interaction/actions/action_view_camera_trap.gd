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
	reaches_own_cell = true


func _applies(ctx: ActionContext) -> bool:
	return ctx.tile_interaction != null and ctx.occupant() is CameraTrap


func icon_for(ctx: ActionContext) -> Texture2D:
	var trap := ctx.occupant() as CameraTrap
	return _ICON_NEW if trap != null and trap.unseen_count() > 0 else _ICON_SEEN


func execute(ctx: ActionContext) -> void:
	ctx.tile_interaction.view_camera_trap(ctx.occupant() as CameraTrap)
