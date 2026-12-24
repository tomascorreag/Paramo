class_name WorldOccupant
extends Node2D

# ============================================================================
# WorldOccupant
# ============================================================================
#
# Anything that stands on cells of the TileGrid: plants, rocks and camera traps
# (through CellProp, the one-cell version with a sprite and a shadow) and the
# built structures (through Traversal). It owns the claim on the grid, so no
# subclass talks to the occupant registry itself:
#
#   - say which cells with `occupied_cells()`,
#   - call `claim_cells()` once standing. The claim renews itself after every
#     Pathfinder rebuild, which starts from an empty registry,
#   - leaving the tree releases it; `release_cells()` does so earlier, for a node
#     that gives its cells up before it is freed.
#
# ============================================================================


# Set by a subclass that is handed one (Traversal.configure); otherwise found by
# group on the first claim.
var _pathfinder: Pathfinder


# --- What the world asks ----------------------------------------------------

## Identifier in the occupant registry; a world object's is its data id.
func occupant_kind() -> StringName:
	return &""


## True makes the cell unwalkable for as long as this stands (TileGrid.is_walkable).
func blocks_movement() -> bool:
	return false


## Extra cost of stepping onto the cell (Pathfinder).
func walk_penalty() -> float:
	return 0.0


## Whether placing something here may free this node instead of being refused.
## `by_building`: what is placed is something built, not a plant.
func is_displaceable(_by_building: bool = false) -> bool:
	return false


## The cells this has an effect on, outlined while its menu is open (CellOutline).
## Empty = nothing to show.
func area_cells() -> Array[Vector2i]:
	return []


## Something the player builds. It clears any plant off the cells it claims.
func is_built() -> bool:
	return false


## Whether this grows: feet wear it, fire takes it, and FireManager and
## RegrowthManager call the four below only when it is true.
func is_plant() -> bool:
	return false


func trample(_amount: float) -> void:
	pass


func apply_burn_material() -> void:
	pass


## 0 untouched, 1 burnt out.
func set_burn_amount(_t: float) -> void:
	pass


func clear_burn_material() -> void:
	pass


# --- The claim --------------------------------------------------------------

func occupied_cells() -> Array[Vector2i]:
	return []


## Claim every cell of `occupied_cells()` and keep the claim across rebuilds.
##
## Hung off `grid_rebuilt`, never `graph_changed`: every edit emits the latter,
## and a claim bumps `structure_version`, so a standing fence would drop the edge
## cache once per tile of a new run. A cell already held is skipped for the same
## reason.
func claim_cells() -> void:
	# A dying node must not re-claim: removing something rebuilds the grid in the
	# same frame, before the deferred free lands.
	if not is_inside_tree() or is_queued_for_deletion():
		return
	var pf := pathfinder()
	if pf == null:
		return
	if not pf.grid_rebuilt.is_connected(claim_cells):
		pf.grid_rebuilt.connect(claim_cells)
	var grid := pf.grid()
	if grid == null:
		return
	for c: Vector2i in occupied_cells():
		if grid.occupant_at(c) != self:
			grid.set_occupant(c, self)


func release_cells() -> void:
	if not is_instance_valid(_pathfinder):
		return
	if _pathfinder.grid_rebuilt.is_connected(claim_cells):
		_pathfinder.grid_rebuilt.disconnect(claim_cells)
	var grid := _pathfinder.grid()
	if grid == null:
		return
	for c: Vector2i in occupied_cells():
		grid.clear_occupant(c, self)


## The scene's Pathfinder, or null (previews and tests without one).
func pathfinder() -> Pathfinder:
	if not is_instance_valid(_pathfinder):
		_pathfinder = get_tree().get_first_node_in_group(Pathfinder.GROUP_NAME) as Pathfinder
	return _pathfinder


func _exit_tree() -> void:
	release_cells()
