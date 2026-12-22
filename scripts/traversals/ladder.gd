class_name Ladder
extends Traversal

# ============================================================================
# Ladder
# ============================================================================
#
# Vertical climb between two flat floors at different altitudes separated by
# a camera-facing wall (NE or NW face, Minecraft-style). Spans ONE cardinal
# cell: origin `C` -> top `C + dir`, where `dir ∈ {NE=(0,-1), NW=(-1,0)}`.
# Height must be a positive integer number of full cubes (altitude delta =
# 2 * k, k >= 1).
#
# Painted tiles:
#   - k LADDER_* tiles stacked at the ORIGIN cell `C` at altitudes
#     `base+1, base+3, …, base+(2k-1)`, one per full cube. Painting on C
#     (not C+dir) places the sprite's back-face — drawn on the tile's
#     NE/NW side — on the shared diamond plane between C and the wall at
#     C+dir, so the ladder visually "hangs" on the wall from camera view.
#     The tiles are NOT walkable (absent from tile_grid._SHAPES) and don't
#     participate in shape-based pathfinding.
#
# Pathfinding:
#   - Climb is expressed as a Pathfinder "traversal edge" between origin and
#     top cells. The edge bypasses the shape-based altitude check in
#     TileGrid.can_transition, so A* can take one step up/down the ladder
#     regardless of the altitude delta. The edge survives rebuild().
#
# ============================================================================


enum Result {
	OK,
	NOT_WALKABLE_ORIGIN,
	NOT_WALKABLE_TOP,
	BAD_DIRECTION,
	BAD_HEIGHT,
	OCCUPIED,
	SAME_CELL,
}


# NE and NW are the camera-facing wall faces in this project's iso compass
# (see tile_slots.gd). SE/SW are the hidden back sides of a cube and don't
# show a ladder sprite — we reject those directions outright.
const VALID_DIRS: Array = [Vector2i(0, -1), Vector2i(-1, 0)]

# Upper limit on climb height (in full cubes). Caps find_candidates' scan and
# clamps pathological validations. The real ceiling is whether the structure
# layer stack covers the altitudes we want to paint at.
const MAX_HEIGHT_CUBES: int = 4

# Grid cells a ladder claims, however tall it is: the foot and the landing (see
# occupied_cells). Named so the per-tile placement price has something to read
# other than a literal 2.
const OCCUPIED_CELLS: int = 2


@export var origin_cell: Vector2i
@export var top_cell: Vector2i
@export var base_altitude: int = 0
@export var height_cubes: int = 1


# ----------------------------------------------------------------------------
# Configuration & build
# ----------------------------------------------------------------------------

# Prepare a freshly-instantiated Ladder for building. Call before `build()`.
static func configure(
	inst: Ladder,
	origin: Vector2i,
	top: Vector2i,
	base_alt: int,
	placer: StructurePlacer,
	pf: Pathfinder,
) -> void:
	inst.origin_cell = origin
	inst.top_cell = top
	inst.base_altitude = base_alt
	inst._placer = placer
	inst._pathfinder = pf


## Returns true on success, false if the ladder couldn't be built. When false,
## no traversal edge is registered and the caller is responsible for freeing
## this node — the partial paint state has been rolled back.
func build() -> bool:
	if not _is_configured():
		return false

	var top_tile := _pathfinder.get_tile(top_cell)
	if top_tile == null:
		push_error("Ladder.build(): no tile at top_cell %s." % top_cell)
		return false
	var top_alt: int = top_tile.altitude_low
	height_cubes = (top_alt - base_altitude) / 2

	var plan := plan_tiles(origin_cell, top_cell, base_altitude, top_alt)
	if plan.is_empty():
		push_error(
			"Ladder.build(): invalid geometry origin=%s top=%s base_alt=%s top_alt=%s."
			% [origin_cell, top_cell, base_altitude, top_alt]
		)
		return false

	if not _paint_plan(plan):
		return false
	# Both are live on the current grid, and the painted LADDER_* tiles are
	# decorative (skipped by TileGrid ingest), so no rebuild is needed.
	_pathfinder.add_traversal_edge(origin_cell, top_cell)
	claim_cells()
	_stand_at(origin_cell, base_altitude)
	return true


# The edge is the ladder's own; the base takes care of tiles and claim.
func despawn(placer: StructurePlacer) -> void:
	if _pathfinder != null:
		_pathfinder.remove_traversal_edge(origin_cell, top_cell)
	super.despawn(placer)


# Includes top_cell even though no tile is painted there (the sprite hangs on the
# wall between the two): a second structure must not root on the same landing,
# and a player standing on it is still "on" the ladder when it is removed.
func occupied_cells() -> Array[Vector2i]:
	return [origin_cell, top_cell]


# Identifies the ladder in the unified occupant registry. Other systems query
# `tile_grid.occupants_of_kind(&"ladder")` to find every ladder cell.
func occupant_kind() -> StringName:
	return &"ladder"


# Returns the (cell, kind, altitude) entries a ladder would paint between
# cells `a` and `b` at altitudes `alt_a` and `alt_b`. Pure — no side effects.
# Empty array when the geometry is invalid: same altitude (no height),
# non-multiple of 2 delta, or a direction from the lower cell to the upper
# cell that is not NE or NW (ladders only hang on camera-facing walls).
#
# The caller may pass the pair in either order; the function orients by
# altitude so `plan_tiles(lower, upper, low, high)` and
# `plan_tiles(upper, lower, high, low)` produce the same plan. The ladder
# tiles always paint on the LOWER cell so the back-face renders on the
# shared NE/NW plane between lower and upper.
static func plan_tiles(
	a: Vector2i, b: Vector2i, alt_a: int, alt_b: int
) -> Array[Dictionary]:
	if alt_a > alt_b:
		return plan_tiles(b, a, alt_b, alt_a)
	var out: Array[Dictionary] = []
	var delta: int = alt_b - alt_a
	if delta == 0 or delta % 2 != 0 or not VALID_DIRS.has(b - a):
		return out

	var kind := _ladder_kind(b - a)
	for i in range(1, delta / 2 + 1):
		out.append({
			"cell": a,
			"kind": kind,
			"altitude": alt_a + 2 * i - 1,
		})
	return out


# ----------------------------------------------------------------------------
# Pure helpers
# ----------------------------------------------------------------------------

# dir is the step from origin to top. The ladder sprite hangs on the wall
# face that is shared between origin and top — i.e. the face on `top`'s side
# pointing BACK toward origin. For dir=NE (0,-1) the top is up-right, and
# the ladder visually drapes down its SW face, which is the same plane as
# origin's NE face. We select the art variant whose sprite is designed to
# render on that plane.
static func _ladder_kind(dir: Vector2i) -> StringName:
	if dir == Vector2i(0, -1):
		return TileSlots.LADDER_NE
	if dir == Vector2i(-1, 0):
		return TileSlots.LADDER_NW
	return &""


# ----------------------------------------------------------------------------
# Validation
# ----------------------------------------------------------------------------

# Validates a ladder spanning cells `a` and `b` in either order. The caller
# may pass the first-clicked cell as `a` and the second-clicked as `b`
# regardless of which is higher — the function orients by altitude and
# checks that the direction from LOWER to UPPER is NE or NW (the only
# camera-facing wall faces that carry a ladder sprite).
#
# Error codes use "ORIGIN" for the first argument and "TOP" for the second
# to match caller-side UX language, not the internal lower/upper roles.
static func validate(
	a: Vector2i,
	b: Vector2i,
	grid: TileGrid,
	blocked_cells: Dictionary = {},
	max_height_cubes: int = MAX_HEIGHT_CUBES,
) -> int:
	if a == b:
		return Result.SAME_CELL
	if grid == null:
		return Result.NOT_WALKABLE_ORIGIN
	if not grid.is_walkable(a):
		return Result.NOT_WALKABLE_ORIGIN
	if not grid.is_walkable(b):
		return Result.NOT_WALKABLE_TOP

	var ai := grid.get_tile(a)
	var bi := grid.get_tile(b)
	if ai == null or bi == null:
		return Result.BAD_HEIGHT
	# Both endpoints must be flats — a ladder from/to a ramp has no sensible
	# anchor altitude.
	if ai.altitude_low != ai.altitude_high or bi.altitude_low != bi.altitude_high:
		return Result.BAD_HEIGHT

	# Equal altitudes: nothing to climb.
	var delta: int = bi.altitude_low - ai.altitude_low
	if delta == 0:
		return Result.BAD_HEIGHT
	# The wall has to face the camera as seen from the LOWER cell. Its column is
	# the upper cell itself, whose tile was fetched above.
	if not VALID_DIRS.has(b - a if delta > 0 else a - b):
		return Result.BAD_DIRECTION
	if delta % 2 != 0 or absi(delta) / 2 > max_height_cubes:
		return Result.BAD_HEIGHT

	if not blocked_cells.is_empty():
		if blocked_cells.has(a) or blocked_cells.has(b):
			return Result.OCCUPIED

	return Result.OK


## Valid second-click endpoints for a ladder rooted at `origin`. Scans all
## four cardinal neighbors and returns the ones that form a valid ladder with
## `origin` — either as the UPPER landing of a bottom-up build (neighbor is
## NE/NW and higher) or the LOWER landing of a top-down build (neighbor is
## SE/SW and lower, so that from lower's perspective the dir to origin is
## NE/NW). Up to 4 cells returned. Respects `max_height_cubes`.
static func find_candidates(
	origin: Vector2i,
	grid: TileGrid,
	max_height_cubes: int = MAX_HEIGHT_CUBES,
	blocked_cells: Dictionary = {},
) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if grid == null:
		return out
	var oi := grid.get_tile(origin)
	if oi == null or not oi.walkable:
		return out
	if oi.altitude_low != oi.altitude_high:
		return out

	const _ALL_DIRS: Array = [
		Vector2i(0, -1),  # NE — bottom-up candidate if higher
		Vector2i(-1, 0),  # NW — bottom-up candidate if higher
		Vector2i(1, 0),   # SE — top-down candidate if lower
		Vector2i(0, 1),   # SW — top-down candidate if lower
	]
	for dir: Vector2i in _ALL_DIRS:
		var nb: Vector2i = origin + dir
		if validate(origin, nb, grid, blocked_cells, max_height_cubes) != Result.OK:
			continue
		out.append(nb)
	return out


## LADDER_NE/LADDER_NW are in TileGrid._DECORATIVE: the ladder sprite hangs on
## the lower floor's cell and that floor must stay walkable. The climb is a
## Pathfinder traversal EDGE, which is live on the current grid the moment it is
## registered (and removed the moment it is dropped) — neither needs the grid
## rebuilt from the layers.
func changes_terrain() -> bool:
	return false


static func result_name(r: int) -> String:
	return _name_in(Result, r)
