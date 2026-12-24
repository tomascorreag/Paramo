class_name ActionBuildTraversal
extends TileAction

# Start building a bridge, a ladder or a fence with the clicked cell as its near
# end. The second click (TraversalPlacementController) picks the far one. One
# instance per kind: `id` is `build_<kind>`, `unlock_id` the kind itself.

# A structure that blocks its own cells can't start under the player's feet: it
# would wall them in on the spot.
var _blocks_its_cells: bool


func _init(kind: StringName, blocks_its_cells: bool = false) -> void:
	id = StringName("build_" + kind)
	icon = ItemRegistry.structure_for(kind).icon
	group = &"build"
	unlock_id = kind
	executes_from_afar = true
	_blocks_its_cells = blocks_its_cells


# Flats only: a ramp has no single altitude to anchor to. The blueprint's verdict
# enforces it for the whole span; asking here too keeps the menu honest about the
# cell that was clicked.
func _applies(ctx: ActionContext) -> bool:
	return ctx.traversal != null and ctx.can_place_here(true) \
			and ctx.tile.altitude_low == ctx.tile.altitude_high \
			and not (_blocks_its_cells and ctx.cell == ctx.player_cell)


func execute(ctx: ActionContext) -> void:
	ctx.tile_interaction.begin_traversal(ctx.cell, unlock_id)
