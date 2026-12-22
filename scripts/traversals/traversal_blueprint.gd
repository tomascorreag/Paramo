class_name TraversalBlueprint
extends RefCounted

## What TraversalPlacementController needs to know about one kind of structure.
## The controller owns the clicks, the walk and the money and never asks which
## kind it is placing; a new structure is a Traversal, a blueprint and a line in
## the controller's list.
##
## `far` is always the second click's cell. Nothing here has side effects.

## What `verdict` answers when the structure can stand.
const OK: String = "OK"

## Unlock id, occupant family and log name.
var kind: StringName
var scene: PackedScene

## True: the far end is aimed on the origin's own altitude, so the ghost can hang
## over water or a drop and say no. False: on whatever tile the click lands on.
var is_level: bool = true


func _init(id: StringName, structure: PackedScene) -> void:
	kind = id
	scene = structure


## Far ends worth marking on the ground.
func candidates(_site: PlacementSite) -> Array[Vector2i]:
	return []


## OK, or the name of the rule it breaks.
func verdict(_site: PlacementSite, _far: Vector2i) -> String:
	return OK


## The tiles it would paint, as { cell, kind, altitude }. Empty = no such shape.
func tiles(_site: PlacementSite, _far: Vector2i) -> Array[Dictionary]:
	return []


## How many tiles it is charged for.
func span(site: PlacementSite, far: Vector2i) -> int:
	return tiles(site, far).size()


## The far end `budget` tiles reach, or NO_CELL for none. Only a fence gives way:
## a wall that stops early is still a wall, a bridge that does is a walkway into
## the gap, so the others keep their length and are refused instead.
func within_budget(_site: PlacementSite, far: Vector2i, _budget: int) -> Vector2i:
	return far


## Cells the builder must not stand on.
func keep_clear(site: PlacementSite, far: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for tile: Dictionary in tiles(site, far):
		out.append(tile["cell"])
	return out


## The nodes to build, configured, in build order and in no tree yet. Each covers
## an equal share of `span`.
func structures(
	_site: PlacementSite, _far: Vector2i, _placer: StructurePlacer
) -> Array[Traversal]:
	return []
