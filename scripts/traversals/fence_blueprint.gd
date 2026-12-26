class_name FenceBlueprint
extends TraversalBlueprint

## Placing a run of Fences, one node per cell, so the trash action takes out
## exactly the tile it points at. A second click on the origin plants just one.


func _init() -> void:
	super(&"fence", preload("res://scenes/traversals/fence.tscn"))


func candidates(site: PlacementSite) -> Array[Vector2i]:
	return Fence.find_candidates(site.origin, site.grid(), Fence.MAX_CELLS,
			site.blocked, site.player_cell())


func verdict(site: PlacementSite, far: Vector2i) -> String:
	return Fence.result_name(Fence.validate(site.origin, far, site.grid(),
			site.blocked, Fence.MAX_CELLS, site.player_cell()))


func tiles(site: PlacementSite, far: Vector2i) -> Array[Dictionary]:
	var cells := Fence.plan_cells(site.origin, far)
	# Every cell counts as a fence for the others' orientation, so the ghost shows
	# the line it will become instead of a row of unconnected posts.
	var pending: Dictionary = {}
	for c: Vector2i in cells:
		pending[c] = true
	var altitude: int = site.altitude_of(site.origin)
	var out: Array[Dictionary] = []
	for c: Vector2i in cells:
		out.append({
			"cell": c,
			"kind": Fence.kind_at(c, site.grid(), pending),
			"altitude": altitude,
		})
	return out


func span(site: PlacementSite, far: Vector2i) -> int:
	return Fence.plan_cells(site.origin, far).size()


## A run is a line being dragged out, so the useful answer to a short purse is
## "it stops here", not "this is red". NO_CELL also for a true diagonal.
func within_budget(site: PlacementSite, far: Vector2i, budget: int) -> Vector2i:
	var cells := Fence.plan_cells(site.origin, far)
	var last: int = mini(budget, cells.size()) - 1
	return cells[last] if last >= 0 else Pathfinder.NO_CELL


## In order along the run, so `build_index` rises with it: a run that crosses
## this one later loses the tie at the junction and this line reads as continuous.
func structures(
	site: PlacementSite, far: Vector2i, placer: StructurePlacer
) -> Array[Traversal]:
	var altitude: int = site.altitude_of(site.origin)
	var out: Array[Traversal] = []
	for c: Vector2i in Fence.plan_cells(site.origin, far):
		var fence: Fence = scene.instantiate()
		Fence.configure(fence, c, altitude, placer, site.pathfinder)
		out.append(fence)
	return out
