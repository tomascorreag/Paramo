class_name Bridge
extends Traversal

# ============================================================================
# Bridge
# ============================================================================
#
# A variable-length bridge: entry HALF_STAIR, one or more HALF_CUBE decks,
# exit HALF_STAIR. Spans a cardinal-diagonal line between two same-altitude
# endpoints on the TileGrid. Painted on the shared Structures layers spawned
# by StructureLayerManager.
#
# Altitude layout (verified against tile_grid.gd):
#   - Entry stair  -> Structures<base_altitude>     (low end = N, high = N+1)
#   - Deck tiles   -> Structures<base_altitude + 1> (FLAT sits flush at the
#                                                    layer's altitude N+1)
#   - Exit stair   -> Structures<base_altitude>     (rise points back toward
#                                                    origin)
#
# ============================================================================


enum Result {
	OK,
	NOT_WALKABLE_ORIGIN,
	NOT_WALKABLE_FAR,
	ALTITUDE_MISMATCH,
	NOT_DIAGONAL,
	TOO_SHORT,
	TOO_LONG,
	SAME_CELL,
	OCCUPIED,
	TERRAIN_IN_THE_WAY,
}


# Upper bound on bridge length in grid steps. Matches Bridge.find_candidates'
# default scan window so UX (candidate hints) and validator (commit check)
# agree on what "too long" means. Passing a different cap to either function
# stays supported via the `max_length` parameter.
const MAX_LENGTH: int = 20


@export var origin_cell: Vector2i
@export var far_cell: Vector2i
@export var base_altitude: int = 0


# ----------------------------------------------------------------------------
# Configuration & build
# ----------------------------------------------------------------------------

# Prepare a freshly-instantiated Bridge for building. Call before `build()`.
static func configure(
	inst: Bridge,
	origin: Vector2i,
	far: Vector2i,
	base_alt: int,
	placer: StructurePlacer,
	pf: Pathfinder,
) -> void:
	inst.origin_cell = origin
	inst.far_cell = far
	inst.base_altitude = base_alt
	inst._placer = placer
	inst._pathfinder = pf


## Returns true on success, false if the bridge couldn't be built. On false,
## any partially-painted tiles are rolled back and the caller should free the
## node.
func build() -> bool:
	if not _is_configured():
		return false

	var plan := plan_tiles(origin_cell, far_cell, base_altitude)
	if plan.is_empty():
		push_error("Bridge.build(): invalid geometry between %s and %s." % [origin_cell, far_cell])
		return false

	if not _paint_plan(plan):
		return false
	# Rebuild starts a fresh TileGrid with no occupants, so claim after it.
	_pathfinder.rebuild()
	claim_cells()
	_stand_at(origin_cell, base_altitude)
	return true


# Identifies the bridge in the unified occupant registry. Other systems query
# `tile_grid.occupants_of_kind(&"bridge_deck")` to find every bridge cell.
func occupant_kind() -> StringName:
	return &"bridge_deck"


# Returns the (cell, kind, altitude) entries a bridge would paint between
# `origin` and `far`. Empty array only when the geometry has no orthogonal
# cardinal axis (same cell or true diagonal). For steps == 1, returns the two
# stairs with no deck — validator still flags this as TOO_SHORT, but the plan
# is useful for previews. Pure — no scene-tree or pathfinder side effects.
static func plan_tiles(origin: Vector2i, far: Vector2i, base_altitude: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var dir := _step_direction(origin, far)
	if dir == Vector2i.ZERO:
		return out
	var steps: int = absi(far.x - origin.x) + absi(far.y - origin.y)

	var entry_kind := _entry_stair_kind(dir)
	var exit_kind := _exit_stair_kind(dir)
	var deck_kind := TileSlots.FLAT
	var deck_altitude: int = base_altitude + 1

	out.append({"cell": origin, "kind": entry_kind, "altitude": base_altitude})
	for i in range(1, steps):
		out.append({"cell": origin + dir * i, "kind": deck_kind, "altitude": deck_altitude})
	out.append({"cell": far, "kind": exit_kind, "altitude": base_altitude})
	return out


# ----------------------------------------------------------------------------
# Pure helpers (testable without a tree)
# ----------------------------------------------------------------------------

# Entry stair rises toward the deck (toward far_cell).
# Per tile_slots compass:
#   dir ( 0, -1)  NE-ward  -> HALF_STAIR_NE
#   dir (-1,  0)  NW-ward  -> HALF_STAIR_NW
#   dir ( 1,  0)  SE-ward  -> HALF_STAIR_SE
#   dir ( 0,  1)  SW-ward  -> HALF_STAIR_SW
static func _entry_stair_kind(dir: Vector2i) -> StringName:
	if dir == Vector2i( 0, -1): return TileSlots.HALF_STAIR_NE
	if dir == Vector2i(-1,  0): return TileSlots.HALF_STAIR_NW
	if dir == Vector2i( 1,  0): return TileSlots.HALF_STAIR_SE
	if dir == Vector2i( 0,  1): return TileSlots.HALF_STAIR_SW
	return &""


# Exit stair rises back toward origin — i.e. the entry stair for the opposite
# direction.
static func _exit_stair_kind(dir: Vector2i) -> StringName:
	return _entry_stair_kind(-dir)


# ----------------------------------------------------------------------------
# Validation
# ----------------------------------------------------------------------------

# Pure validator against a TileGrid. Controller calls via `pathfinder.grid()`.
# `blocked_cells` is an optional `{Vector2i: any}` set — any cell along the
# bridge plan present in the dict yields Result.OCCUPIED (endpoints included).
# `player_cell` is checked against INTERIOR cells only — the player may stand
# on an endpoint when building a bridge that attaches to their own cell, but
# the structure cannot be built across them.
static func validate(
	origin: Vector2i,
	far: Vector2i,
	grid: TileGrid,
	blocked_cells: Dictionary = {},
	max_length: int = MAX_LENGTH,
	player_cell: Vector2i = Pathfinder.NO_CELL,
) -> int:
	if origin == far:
		return Result.SAME_CELL
	if grid == null:
		return Result.NOT_WALKABLE_ORIGIN
	if not grid.is_walkable(origin):
		return Result.NOT_WALKABLE_ORIGIN
	if not grid.is_walkable(far):
		return Result.NOT_WALKABLE_FAR

	var d := far - origin
	if d.x != 0 and d.y != 0:
		return Result.NOT_DIAGONAL
	var steps: int = absi(d.x) + absi(d.y)
	if steps < 2:
		return Result.TOO_SHORT
	if steps > max_length:
		return Result.TOO_LONG

	var oi := grid.get_tile(origin)
	var fi := grid.get_tile(far)
	if oi == null or fi == null:
		return Result.ALTITUDE_MISMATCH
	# Only flats allowed as endpoints (ramps have low != high).
	if oi.altitude_low != oi.altitude_high or fi.altitude_low != fi.altitude_high:
		return Result.ALTITUDE_MISMATCH
	if oi.altitude_low != fi.altitude_low:
		return Result.ALTITUDE_MISMATCH

	var dir := _step_direction(origin, far)
	if not blocked_cells.is_empty():
		for i in range(0, steps + 1):
			if blocked_cells.has(origin + dir * i):
				return Result.OCCUPIED
	if player_cell != Pathfinder.NO_CELL:
		for i in range(1, steps):  # interior cells only — endpoints are fine
			if origin + dir * i == player_cell:
				return Result.OCCUPIED
	for i in range(1, steps):
		if _buries_deck(grid.get_tile(origin + dir * i), oi.altitude_low + 1):
			return Result.TERRAIN_IN_THE_WAY

	return Result.OK


# Whether the ground at a cell tops a deck laid at `deck` altitude. TileGrid keeps the
# highest tile of a cell, so the walker would meet the hill and not the bridge.
static func _buries_deck(ground: CellData, deck: int) -> bool:
	if ground == null:
		return false
	if not ground.walkable or ground.rise_dir != Vector2i.ZERO:
		return ground.altitude_high >= deck
	return ground.altitude_high > deck


## Closest valid endpoint per cardinal direction. For each of the 4 cardinals,
## walks outward from `origin + dir * 2` and returns the first endpoint that
## passes `validate(...) == OK`. Returns up to 4 cells (some directions may
## have no valid endpoint within `max_scan` steps).
static func find_candidates(
	origin: Vector2i,
	grid: TileGrid,
	max_scan: int = 20,
	blocked_cells: Dictionary = {},
	player_cell: Vector2i = Pathfinder.NO_CELL,
) -> Array[Vector2i]:
	return _nearest_per_cardinal(origin, 2, max_scan, func(far: Vector2i) -> bool:
		return validate(origin, far, grid, blocked_cells, MAX_LENGTH, player_cell) == Result.OK)


static func result_name(r: int) -> String:
	return _name_in(Result, r)
