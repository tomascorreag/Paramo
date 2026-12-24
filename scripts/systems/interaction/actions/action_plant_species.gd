class_name ActionPlantSpecies
extends TileAction

# Plant one species on a walkable tile. One instance per plantable species,
# constructed by TileInteractionController with the species id and its icon;
# `id` is `plant_<species>` and `unlock_id` is the species itself, so the
# shop entry, the unlock price and this action all key on the same name.
# Grouped under "plant" — the radial fans the group out from however many
# species the run's ecosystem sells.


var species: StringName = &"frailejon"


func _init(kind: StringName = &"frailejon", icon_tex: Texture2D = null) -> void:
	species = kind
	id = StringName("plant_" + String(kind))
	icon = icon_tex
	group = &"plant"
	unlock_id = kind


func _applies(ctx: ActionContext) -> bool:
	# Not in a fire: it would burn out around a plant it never knew was there.
	return ctx.can_place_here() and not FireManager.is_burning(ctx.cell)


func execute(ctx: ActionContext) -> void:
	ctx.tile_interaction.plant_species(ctx.cell, species)
