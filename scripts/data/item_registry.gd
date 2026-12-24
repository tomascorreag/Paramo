@tool
class_name ItemRegistry
extends RefCounted

## Looks an item up by id, plant or structure alike, and lists the structures.
##
## Structures are a list of their own because ObjectRegistry.ALL feeds the scatter: every
## entry there is rolled for from the object rng.

## A new structure is a `.tres` under resources/structures/ and a line here.
const STRUCTURES: Array[StructureData] = [
	preload("res://resources/structures/ladder.tres"),
	preload("res://resources/structures/bridge.tres"),
	preload("res://resources/structures/fence.tres"),
	preload("res://resources/structures/camera_trap.tres"),
]


## The item registered as `id`, or null.
static func item_for(id: StringName) -> ItemData:
	var structure := structure_for(id)
	return structure if structure != null else ObjectRegistry.data_for(id)


## `item_for`, or null for anything that is not a structure.
static func structure_for(id: StringName) -> StructureData:
	for structure: StructureData in STRUCTURES:
		if structure.id == id:
			return structure
	return null
