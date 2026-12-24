class_name ActionContext
extends RefCounted

# ============================================================================
# ActionContext
# ============================================================================
#
# Bundle of per-click data handed to every TileAction.is_available() and
# execute() call. Built once per right-click by TileInteractionController and
# discarded when the menu closes.
#
# Keep this minimal: `cell`, `tile` and `occupant()` cover the availability checks
# the core actions need. The service refs let actions reach behavior on the
# controllers (begin_traversal, plant_species, remove_at).
#
# ============================================================================


var cell: Vector2i
var tile: CellData
var player_cell: Vector2i
# The Player node — actions read player state (cell, held_item, …) to gate
# availability and act on execute.
var player: Player

# Set of cells reachable from the player's current cell, keyed by Vector2i
# (values are `true`). Injected by TileInteractionController from
# Pathfinder.reachable_from(); read by TileAction.is_offerable to decide whether
# a far tile's action can be reached. Defaults to {} (never null) so `.has()` is
# safe for callers/tests that don't populate it.
var reachable: Dictionary = {}

# --- Injected services (temporary — see header note) -----------------------

var tile_interaction: TileInteractionController
var traversal: TraversalPlacementController
var pathfinder: Pathfinder

# The scene's UnlockState ("unlocks" group), or null. Null means "everything
# unlocked and free" — bare test scenes don't carry the token economy.
var unlocks: UnlockState = null

# The scene's SpeciesCodex ("species_codex" group), or null. Null means "no discovery
# system", i.e. everything already known — same rule as `unlocks`. Injected
# rather than looked up because a TileAction is a RefCounted with no tree.
var codex: SpeciesCodex = null

# Whether a first identification raises the journal on the species' page. Off for
# the cinematic director, whose shots open the book on their own beat.
var opens_journal: bool = true


## What stands on the cell, or null.
func occupant() -> WorldOccupant:
	var grid := pathfinder.grid() if pathfinder != null else null
	return grid.occupant_at(cell) if grid != null else null


## Whether something may be put here: ground with nothing on it, or with a plant
## that gives way (TileGrid.gives_way). Without that exception the natural scatter
## would lock the player out of a third of the map.
func can_place_here(by_building: bool = false) -> bool:
	return tile_interaction != null and tile != null and tile.walkable \
			and TileGrid.gives_way(occupant(), by_building)
