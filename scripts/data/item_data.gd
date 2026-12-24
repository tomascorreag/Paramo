@tool
class_name ItemData
extends Resource

## What the shop, the build menu and the tutorial need to know about a kind of thing,
## whatever it is. WorldObjectData (rocks, plants) and StructureData (ladder, fence)
## derive from it, so a consumer asks ItemRegistry.item_for(id) and never which one it
## got.
##
## Not every item is for sale: no `icon` means the player cannot buy or place it. That is
## the rocks and the grasses, which come with the mountain.

## Identity used by the registry on TileGrid (occupants_of_kind(id)). Must
## match the Node2D's occupant_kind() return value.
@export var id: StringName = &""

@export_group("Shop")
## The glyph the radial menu places this with. Null means it is not for sale.
@export var icon: Texture2D = null

## One-time price in tokens (UnlockState).
@export var unlock_price: float = 10.0

## Translation key of the tutorial's line for placing this. Empty falls back to the
## step's generic line.
@export var build_hint_key: StringName = &""


## Whether placing one also spends water, at UnlockState.placement_water_cost_per_tile.
func costs_water() -> bool:
	return false
