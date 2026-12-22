class_name BridgeBlueprint
extends TraversalBlueprint

## Placing a Bridge: any length up to the maximum, charged by the cell, both
## stair ends included.


func _init() -> void:
	super(&"bridge", preload("res://scenes/traversals/bridge.tscn"))


func candidates(site: PlacementSite) -> Array[Vector2i]:
	return Bridge.find_candidates(site.origin, site.grid(), Bridge.MAX_LENGTH,
			site.blocked, site.player_cell())


func verdict(site: PlacementSite, far: Vector2i) -> String:
	return Bridge.result_name(Bridge.validate(site.origin, far, site.grid(),
			site.blocked, Bridge.MAX_LENGTH, site.player_cell()))


func tiles(site: PlacementSite, far: Vector2i) -> Array[Dictionary]:
	return Bridge.plan_tiles(site.origin, far, site.altitude_of(site.origin))


func structures(
	site: PlacementSite, far: Vector2i, placer: StructurePlacer
) -> Array[Traversal]:
	var bridge: Bridge = scene.instantiate()
	Bridge.configure(bridge, site.origin, far, site.altitude_of(site.origin),
			placer, site.pathfinder)
	return [bridge]
