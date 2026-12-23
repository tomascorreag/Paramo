class_name ActionRemove
extends TileAction

# Take down whatever of one class stands on the clicked cell: a structure, a
# plant, a rock, a camera trap. One instance per class, so each keeps its own id
# and glyph.

# The occupant's class (Bridge, Rock, …).
var _type: Script


func _init(action_id: StringName, type: Script, icon_tex: Texture2D,
		from_own_cell: bool = false) -> void:
	id = action_id
	icon = icon_tex
	reaches_own_cell = from_own_cell
	_type = type


func _applies(ctx: ActionContext) -> bool:
	var occupant := ctx.occupant()
	if ctx.tile_interaction == null or not is_instance_of(occupant, _type):
		return false
	# Not a bridge or ladder from under the player: it would strand them.
	return not (occupant is Traversal
			and (occupant as Traversal).occupies_cell(ctx.player_cell))


func execute(ctx: ActionContext) -> void:
	ctx.tile_interaction.remove_at(ctx.cell)
