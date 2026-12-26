class_name LadderBlueprint
extends TraversalBlueprint

## Placing a Ladder: one step to a higher or a lower floor, whichever end was
## clicked first.


func _init() -> void:
	super(&"ladder", preload("res://scenes/traversals/ladder.tscn"))
	is_level = false


func candidates(site: PlacementSite) -> Array[Vector2i]:
	return Ladder.find_candidates(site.origin, site.grid(), Ladder.MAX_HEIGHT_CUBES,
			site.blocked)


func verdict(site: PlacementSite, far: Vector2i) -> String:
	return Ladder.result_name(Ladder.validate(site.origin, far, site.grid(), site.blocked))


func tiles(site: PlacementSite, far: Vector2i) -> Array[Dictionary]:
	if site.grid() == null or site.grid().get_tile(far) == null:
		return []  # no landing to measure the height against
	return Ladder.plan_tiles(site.origin, far,
			site.altitude_of(site.origin), site.altitude_of(far))


## The two cells it claims, whatever its height: height buys no extra ground.
## Pricing a tall climb higher would be a balance call.
func span(_site: PlacementSite, _far: Vector2i) -> int:
	return Ladder.OCCUPIED_CELLS


## Both ends stay walkable, so the builder may stand on either.
func keep_clear(_site: PlacementSite, _far: Vector2i) -> Array[Vector2i]:
	return []


func structures(
	site: PlacementSite, far: Vector2i, placer: StructurePlacer
) -> Array[Traversal]:
	# A Ladder's origin is its foot; a top-down build clicked the landing first.
	var foot: Vector2i = site.origin
	var top: Vector2i = far
	if site.altitude_of(top) < site.altitude_of(foot):
		foot = far
		top = site.origin
	var ladder: Ladder = scene.instantiate()
	Ladder.configure(ladder, foot, top, site.altitude_of(foot), placer, site.pathfinder)
	return [ladder]
