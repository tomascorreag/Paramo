class_name TileGrid
extends RefCounted

# ============================================================================
# TileGrid
# ============================================================================
#
# Collapsed replacement for the prior TileTopology + ElevationGrid split. One
# class that:
#
#   1. Owns the SHAPE lookup table (tile_kind -> rise direction / ramp size).
#   2. Reads altitude from each TileMapLayer's "altitude" metadata (int,
#      half-steps). All tiles on a layer share the layer's altitude.
#   3. Builds the per-cell state (a 2D CellData array) by scanning a set of
#      TileMapLayers.
#   4. Answers walkability, altitude, and transition queries for pathfinding.
#
# ----------------------------------------------------------------------------
# Storage: 2D CellData array
# ----------------------------------------------------------------------------
#
# Cells are held in `_tiles: Array[Array[CellData]]` sized to the union of all
# TileMapLayer used_rects, with the origin offset stored in `_bounds`. Cells
# with no tile on any layer are `null` slots.
#
# Assumption: no new cell positions are added at runtime — only the contents
# of existing cells change (health, moisture, biodiversity, occupancy). The
# TileMap footprint is the whole playfield. If that assumption breaks, call
# rebuild() with the expanded layer set.
#
# Mutating per-cell runtime fields: `get_tile(cell)` returns the live
# CellData; change fields on it in place (RefCounted, shared instance).
#
# ----------------------------------------------------------------------------
# Altitude unit
# ----------------------------------------------------------------------------
#
# Altitudes are INTEGER half-steps. One half-step = 8 screen pixels.
# A FULL_CUBE step = 2 half-steps. A HALF_CUBE step = 1 half-step.
#
# For ramps, the layer's altitude is the LOW end. The HIGH end is derived as
# `low + ramp_size` where `ramp_size` comes from the shape table (full
# slope/stair = 2, half slope/stair = 1). Paint ramps on their LOW-end layer.
#
# ----------------------------------------------------------------------------
# Stair convention (LOCKED — lower layer, positive deltas)
# ----------------------------------------------------------------------------
#
# Paint the stair where its FEET land. A STAIR_NE on a layer with altitude 0
# bridges altitude 0 (low end) to altitude 2 (high end). The stair ART is
# calibrated so its low end sits at the altitude-0 walkable surface line and
# its high end visually reaches the altitude-2 line.
#
# ----------------------------------------------------------------------------
# Column stacking rule
# ----------------------------------------------------------------------------
#
# Multiple layers can contribute tiles to the same (x, y) cell. When they do,
# the HIGHEST-altitude walkable tile wins — you stand on the tallest stack.
# A non-walkable tile (WALL_*) at or above the tallest walkable tile blocks
# the column.
#
# Cells with no tile on any layer aren't tracked: `is_walkable()` returns
# false for them, `can_transition()` rejects edges into them.
#
# ============================================================================


const _TILE_KIND_FIELD: String = "tile_kind"
const _WALKABLE_FIELD: String = "walkable"
const _ALTITUDE_META: String = "altitude"

# Largest flat-to-flat altitude gap (half-steps) the player can climb on foot
# without a ladder — a "scramble". 2 half-steps = one full cube. Anything
# taller still needs a ladder (or a ramp). See can_transition / classify_step.
const _SCRAMBLE_MAX_DELTA: int = 2


# Classification of a single 4-connected step, shared by the pathfinder (route
# cost) and the player (step timing / visual). The geometry rules live here so
# both callers agree. See classify_step().
enum StepKind {
	FLAT,       # same-altitude flat-to-flat (or any non-elevation step)
	RAMP_AXIS,  # along a ramp's rise axis (walking up/down a stair/slope)
	RAMP_SIDE,  # perpendicular onto/off a ramp's side
	SCRAMBLE,   # flat-to-flat ledge, 0 < |Δalt| <= _SCRAMBLE_MAX_DELTA, no ladder
	LADDER,     # crosses a registered traversal edge
}


# --- Shape table: pure rise semantics, no altitude math --------------------
#
# Each entry: { ramp_size: int (0 for flats), rise: Vector2i (ZERO for flats) }
# Shapes NOT in this dict are treated as non-walkable (WALL_*, EDGE_*,
# decorative tiles).
const _RISE_NE: Vector2i = Vector2i( 0, -1)
const _RISE_NW: Vector2i = Vector2i(-1,  0)
const _RISE_SE: Vector2i = Vector2i( 1,  0)
const _RISE_SW: Vector2i = Vector2i( 0,  1)

const _SHAPES: Dictionary = {
	# --- Flats (sit flush on their layer's altitude) -----------------------
	&"FLAT":            {"ramp_size": 0, "rise": Vector2i.ZERO},
	&"FULL_CUBE":       {"ramp_size": 0, "rise": Vector2i.ZERO},
	&"HALF_CUBE":       {"ramp_size": 0, "rise": Vector2i.ZERO},

	# --- Full-height ramps (low -> low + 2) --------------------------------
	&"SLOPE_NE":        {"ramp_size": 2, "rise": _RISE_NE},
	&"SLOPE_NW":        {"ramp_size": 2, "rise": _RISE_NW},
	&"SLOPE_SE":        {"ramp_size": 2, "rise": _RISE_SE},
	&"SLOPE_SW":        {"ramp_size": 2, "rise": _RISE_SW},

	&"STAIR_NE":        {"ramp_size": 2, "rise": _RISE_NE},
	&"STAIR_NW":        {"ramp_size": 2, "rise": _RISE_NW},
	&"STAIR_SE":        {"ramp_size": 2, "rise": _RISE_SE},
	&"STAIR_SW":        {"ramp_size": 2, "rise": _RISE_SW},

	# --- Half-height ramps (low -> low + 1) --------------------------------
	&"HALF_SLOPE_NE":   {"ramp_size": 1, "rise": _RISE_NE},
	&"HALF_SLOPE_NW":   {"ramp_size": 1, "rise": _RISE_NW},
	&"HALF_SLOPE_SE":   {"ramp_size": 1, "rise": _RISE_SE},
	&"HALF_SLOPE_SW":   {"ramp_size": 1, "rise": _RISE_SW},

	&"HALF_STAIR_NE":   {"ramp_size": 1, "rise": _RISE_NE},
	&"HALF_STAIR_NW":   {"ramp_size": 1, "rise": _RISE_NW},
	&"HALF_STAIR_SE":   {"ramp_size": 1, "rise": _RISE_SE},
	&"HALF_STAIR_SW":   {"ramp_size": 1, "rise": _RISE_SW},

	# Non-walkable (implicitly excluded from this dict):
	#   WALL_NW, WALL_NE, WALL_SE, WALL_SW, EDGE_*
}


# Purely visual tile kinds that must NOT participate in the walkability grid.
# Their gameplay behavior is wired by separate systems (Ladder registers a
# Pathfinder traversal edge). Ingest skips them so they don't overwrite the
# walkable floor they're painted on top of — the ladder sprite lives on the
# lower floor's cell by design, and treating it as a blocking tile would mark
# the floor non-walkable and defeat can_transition()'s traversal-edge override.
const _DECORATIVE: Dictionary = {
	&"LADDER_NE": true, &"LADDER_NW": true,
	# Fences sit ON a walkable floor and must leave it walkable terrain — the
	# blocking is the Fence occupant's blocks_movement(), checked below in
	# is_walkable(). Without this entry the fence would fall through to the
	# "not in _SHAPES" branch and _merge_blocked the floor, which reads the same
	# in game but is NOT the same: resolve_click and the remove action both go
	# through is_terrain_walkable, so a blocked floor makes the fence
	# un-right-clickable and therefore unremovable.
	&"FENCE_NE": true, &"FENCE_NW": true,
}


# Union of all layer used_rects, computed in build(). The 2D array indexes
# off `_bounds.position` so a cell `c` maps to `_tiles[c.y - _bounds.position.y][c.x - _bounds.position.x]`.
var _bounds: Rect2i = Rect2i(0, 0, 0, 0)

# 2D grid of cell state. `_tiles[y_idx][x_idx]` is a CellData or null (no tile
# painted at that cell on any layer).
var _tiles: Array[Array] = []  # Array[Array[CellData]] — typed inner arrays

# Layers in paint order as provided to build().
var _layers: Array[TileMapLayer] = []

# Layer altitudes cached at build time, keyed by layer reference.
var _layer_altitudes: Dictionary[TileMapLayer, int] = {}

# Unique layer altitudes sorted descending — used by resolve_click.
var _altitudes_desc: Array[int] = []

# Distinct cells with at least one tile on any layer, inside the (clipped)
# bounds. Fixed at build(); the denominator for "fraction of the mountain"
# metrics (visitor appeal reads it via FireManager.grid_cell_count).
var _cell_count: int = 0

## Bumped by every mutation that can change the answer to "where can a walker
## step, and what does it cost" — a rebuild, an occupant claimed or released, a
## traversal edge added or dropped.
##
## Pathfinder caches each cell's resolved exits and validates that cache against
## this counter. A SIGNAL would not do: several occupant call sites (Rock,
## Frailejon, Traversal) mutate the grid without anyone emitting
## graph_changed, and they got away with it only because every query used to be
## live. A counter cannot be forgotten at a call site the way a signal can — the
## mutators are all in this file.
var structure_version: int = 0


# ----------------------------------------------------------------------------
# Build
# ----------------------------------------------------------------------------

func build(layers: Array[TileMapLayer], clip_rect: Rect2i = Rect2i()) -> void:
	# `clip_rect` (optional): when its size is non-empty, the working bounds
	# are intersected with it before allocation. Used by procedural maps to
	# bound the walkable grid to the playable disc area, so visual-only cells
	# painted outside (e.g., south-cliff skirts at synthetic coords) don't
	# expand pathfinder bounds and don't get ingested as walkable terrain.
	# Default Rect2i() = no clipping, full union of layer used_rects.
	_layers.clear()
	_layer_altitudes.clear()
	_altitudes_desc.clear()
	_tiles.clear()
	_bounds = Rect2i(0, 0, 0, 0)

	var alt_set: Dictionary[int, bool] = {}
	var valid_layers: Array[TileMapLayer] = []

	for layer in layers:
		if layer == null:
			push_warning("TileGrid: null TileMapLayer in input; skipping.")
			continue
		if layer.tile_set == null:
			push_warning("TileGrid: layer '%s' has no TileSet; skipping." % layer.name)
			continue

		if not layer.has_meta(_ALTITUDE_META):
			push_warning(
				"TileGrid: layer '%s' missing '%s' meta — defaulting to 0. "
				% [layer.name, _ALTITUDE_META]
				+ "Set it in the inspector's Metadata section."
			)

		var alt_variant: Variant = layer.get_meta(_ALTITUDE_META, 0)
		var alt: int = 0
		if alt_variant is int:
			alt = alt_variant
		elif alt_variant is float:
			alt = int(alt_variant)
			push_warning(
				"TileGrid: layer '%s' altitude meta is float (%s); coerced to int %d."
				% [layer.name, alt_variant, alt]
			)
		else:
			push_warning(
				"TileGrid: layer '%s' altitude meta has non-numeric type (%s); defaulting to 0."
				% [layer.name, typeof(alt_variant)]
			)
		_layers.append(layer)
		_layer_altitudes[layer] = alt
		alt_set[alt] = true
		valid_layers.append(layer)

	# Cache sorted altitude list for resolve_click.
	for a in alt_set.keys():
		_altitudes_desc.append(a)
	_altitudes_desc.sort()
	_altitudes_desc.reverse()

	# Compute bounds as the union of every layer's used_rect. Empty bounds
	# stays as (0,0,0,0) — queries return null / false.
	_bounds = _compute_bounds_union(valid_layers)
	if clip_rect.size.x > 0 and clip_rect.size.y > 0:
		_bounds = _bounds.intersection(clip_rect)
	if _bounds.size.x > 0 and _bounds.size.y > 0:
		_allocate_tiles(_bounds.size)

	for layer in _layers:
		_ingest_layer(layer)

	# Count once here rather than incrementing in _put_raw: stacked layers
	# merge-write the same cell several times, so only the post-ingest pass
	# counts distinct cells.
	_cell_count = 0
	for row: Array[CellData] in _tiles:
		for data: CellData in row:
			if data != null:
				_cell_count += 1

	structure_version += 1


func _compute_bounds_union(layers: Array[TileMapLayer]) -> Rect2i:
	var has_any := false
	var result := Rect2i()
	for layer in layers:
		var r := layer.get_used_rect()
		if r.size.x <= 0 or r.size.y <= 0:
			continue
		if not has_any:
			result = r
			has_any = true
		else:
			result = result.merge(r)
	return result


func _allocate_tiles(size: Vector2i) -> void:
	_tiles.resize(size.y)
	for y in size.y:
		var row: Array[CellData] = []
		row.resize(size.x)  # fills with null
		_tiles[y] = row


func _ingest_layer(layer: TileMapLayer) -> void:
	var tile_set := layer.tile_set
	var kind_layer_id := tile_set.get_custom_data_layer_by_name(_TILE_KIND_FIELD)
	if kind_layer_id < 0:
		push_error(
			"TileGrid: layer '%s' TileSet has no '%s' custom data layer."
			% [layer.name, _TILE_KIND_FIELD]
		)
		return

	# Optional per-tile walkable override. When the layer exists and holds
	# `false` for a tile, AND-combines with the shape's baseline walkability:
	# shape-walkable + walkable=false → blocked. When the layer is absent on
	# the tileset, walkability is shape-only (back-compat).
	var walkable_layer_id := tile_set.get_custom_data_layer_by_name(_WALKABLE_FIELD)

	var altitude_low: int = _layer_altitudes.get(layer, 0)

	for cell in layer.get_used_cells():
		# Cells outside the build's effective bounds (e.g., visual-only south
		# cliff skirt cells past the playable disc) are silently skipped —
		# expected when `clip_rect` is set, otherwise no-op since
		# `_compute_bounds_union` already covers every used cell.
		if not _bounds.has_point(cell):
			continue
		var data := layer.get_cell_tile_data(cell)
		if data == null:
			continue

		var kind_raw: Variant = data.get_custom_data_by_layer_id(kind_layer_id)
		var kind_str: String = ""
		if kind_raw is String:
			kind_str = kind_raw as String

		var tex_origin_y: int = data.texture_origin.y

		if kind_str.is_empty():
			_merge_blocked(cell, layer, altitude_low, _visual_top_for_blocked(altitude_low, tex_origin_y))
			continue

		var kind := StringName(kind_str)
		if _DECORATIVE.has(kind):
			continue
		if not _SHAPES.has(kind):
			_merge_blocked(cell, layer, altitude_low, _visual_top_for_blocked(altitude_low, tex_origin_y))
			continue

		if walkable_layer_id >= 0 and not _read_walkable_bool(data, walkable_layer_id):
			_merge_blocked(cell, layer, altitude_low, _visual_top_for_blocked(altitude_low, tex_origin_y))
			continue

		var shape: Dictionary = _SHAPES[kind]
		var ramp_size: int = shape["ramp_size"]
		var rise_dir: Vector2i = shape["rise"]
		var altitude_high: int = altitude_low + ramp_size
		var visual_top := _visual_top_for_walkable(altitude_high, ramp_size, tex_origin_y)
		var entry := CellData.make_walkable(
			layer, kind, rise_dir, altitude_low, altitude_high, visual_top
		)
		_merge_walkable(cell, entry)


static func _read_walkable_bool(data: TileData, layer_id: int) -> bool:
	var raw: Variant = data.get_custom_data_by_layer_id(layer_id)
	if raw is bool:
		return raw
	return false


# For walkable tiles:
#   - Ramps (ramp_size > 0): walkable surface reaches altitude_high regardless
#     of texture_origin.
#   - Flats/cubes (ramp_size == 0): texture_origin.y determines whether the
#     art extends DOWN from walkable (tex_y < 0 → visual_top == altitude_high,
#     e.g. FULL_CUBE default) or extends UP with walkable at the top of the
#     art (tex_y > 0 → visual_top == altitude_high + 2, e.g. FULL_CUBE
#     high-variant). A positive-texture_origin FLAT has no side art and
#     behaves as a top-only face at altitude_high.
static func _visual_top_for_walkable(alt_high: int, ramp_size: int, tex_origin_y: int) -> int:
	if ramp_size > 0:
		return alt_high
	if tex_origin_y > 0:
		return alt_high + 2
	return alt_high


# Non-walkable tiles with positive texture_origin (WALL_*, LADDER_*, edges)
# extend art UP from paint altitude by one full cube. Flip sign → art extends
# downward (rare) keeps visual_top at paint altitude.
static func _visual_top_for_blocked(altitude: int, tex_origin_y: int) -> int:
	if tex_origin_y > 0:
		return altitude + 2
	return altitude


# Merge a walkable tile into `cell`'s slot using the "tallest wins" rule.
func _merge_walkable(cell: Vector2i, entry: CellData) -> void:
	var existing := _get_raw(cell)
	if existing == null:
		_put_raw(cell, entry)
		return

	if not existing.walkable:
		if existing.altitude_low >= entry.altitude_high:
			return
		_put_raw(cell, entry)
		return

	if entry.altitude_high > existing.altitude_high:
		_put_raw(cell, entry)
	elif entry.altitude_high == existing.altitude_high:
		push_warning(
			"TileGrid: cell %s has two walkable tiles at altitude_high=%d; keeping first."
			% [cell, existing.altitude_high]
		)


func _merge_blocked(
	cell: Vector2i, layer: TileMapLayer, altitude: int, visual_top_alt: int = -1
) -> void:
	var existing := _get_raw(cell)
	if existing == null:
		_put_raw(cell, CellData.make_blocked(layer, altitude, visual_top_alt))
		return

	if not existing.walkable:
		if altitude > existing.altitude_low:
			_put_raw(cell, CellData.make_blocked(layer, altitude, visual_top_alt))
		return

	if altitude >= existing.altitude_high:
		_put_raw(cell, CellData.make_blocked(layer, altitude, visual_top_alt))


# Raw 2D-array write. Caller must have ensured `cell` is in bounds. Used only
# internally by merge logic during build.
func _put_raw(cell: Vector2i, data: CellData) -> void:
	var dx := cell.x - _bounds.position.x
	var dy := cell.y - _bounds.position.y
	if dx < 0 or dy < 0 or dx >= _bounds.size.x or dy >= _bounds.size.y:
		push_error("TileGrid: cell %s out of bounds %s — skipping." % [cell, _bounds])
		return
	_tiles[dy][dx] = data


# Raw 2D-array read. Returns null when the cell is out of bounds OR when no
# tile exists at that cell on any layer.
func _get_raw(cell: Vector2i) -> CellData:
	if _bounds.size.x <= 0 or _bounds.size.y <= 0:
		return null
	var dx := cell.x - _bounds.position.x
	var dy := cell.y - _bounds.position.y
	if dx < 0 or dy < 0 or dx >= _bounds.size.x or dy >= _bounds.size.y:
		return null
	return _tiles[dy][dx]


# ----------------------------------------------------------------------------
# Public queries
# ----------------------------------------------------------------------------

func is_walkable(cell: Vector2i) -> bool:
	var t := _get_raw(cell)
	if t == null or not t.walkable:
		return false
	# Occupant blocking: rocks (and future blockers) flip a walkable terrain
	# cell to unwalkable without painting a new tile. Duck-typed so any Node2D
	# exposing blocks_movement() participates — Frailejone, Rock, Bridge,
	# Ladder all do, and they answer differently (rock=true, the rest=false).
	if t.occupant != null and t.occupant.has_method(&"blocks_movement"):
		if t.occupant.blocks_movement():
			return false
	return true


# Terrain-only walkability — ignores occupant blocking. Used by click
# resolution (resolve_click) so a rock-on-walkable-ground still resolves to
# its cell and TileInteractionController can offer the remove-rock action;
# without this, is_walkable would filter the rock cell out before any UI
# code saw it.
func is_terrain_walkable(cell: Vector2i) -> bool:
	var t := _get_raw(cell)
	return t != null and t.walkable


func altitude_center(cell: Vector2i) -> float:
	var t := _get_raw(cell)
	if t == null:
		return 0.0
	return t.altitude_center


## Live CellData for `cell`, or null when out of bounds / unpainted.
## Callers can mutate runtime fields (health, moisture, biodiversity) on the
## returned instance — it's the grid's stored reference.
func get_tile(cell: Vector2i) -> CellData:
	return _get_raw(cell)


## Build a CellData for whatever is painted on `layer` at `cell`, bypassing the
## tallest-wins merge. Useful for hover resolution, which must consider every
## tile in the altitude stack (e.g. the sides of a cube under another cube are
## visible even though only the top cube is stored in _tiles). Returns null
## when the layer has no tile at that cell or is missing the tile_kind custom
## data layer.
func inspect_tile_at(layer: TileMapLayer, cell: Vector2i) -> CellData:
	if layer == null:
		return null
	var tile_set := layer.tile_set
	if tile_set == null:
		return null
	var data := layer.get_cell_tile_data(cell)
	if data == null:
		return null
	var kind_layer_id := tile_set.get_custom_data_layer_by_name(_TILE_KIND_FIELD)
	if kind_layer_id < 0:
		return null
	var kind_raw: Variant = data.get_custom_data_by_layer_id(kind_layer_id)
	var kind_str: String = ""
	if kind_raw is String:
		kind_str = kind_raw as String
	var tex_origin_y: int = data.texture_origin.y
	var altitude_low: int = _layer_altitudes.get(layer, 0)

	if kind_str.is_empty() or not _SHAPES.has(StringName(kind_str)):
		return CellData.make_blocked(
			layer, altitude_low, _visual_top_for_blocked(altitude_low, tex_origin_y)
		)

	var walkable_layer_id := tile_set.get_custom_data_layer_by_name(_WALKABLE_FIELD)
	if walkable_layer_id >= 0 and not _read_walkable_bool(data, walkable_layer_id):
		return CellData.make_blocked(
			layer, altitude_low, _visual_top_for_blocked(altitude_low, tex_origin_y)
		)

	var kind := StringName(kind_str)
	var shape: Dictionary = _SHAPES[kind]
	var ramp_size: int = shape["ramp_size"]
	var rise_dir: Vector2i = shape["rise"]
	var altitude_high: int = altitude_low + ramp_size
	var visual_top := _visual_top_for_walkable(altitude_high, ramp_size, tex_origin_y)
	return CellData.make_walkable(
		layer, kind, rise_dir, altitude_low, altitude_high, visual_top
	)


## Distinct cells carrying at least one tile, inside the clipped bounds.
## The bounds RECT overcounts (a disc-shaped map leaves its corners empty);
## this is the honest "how many tiles is the mountain" total.
func cell_count() -> int:
	return _cell_count


func in_bounds(cell: Vector2i) -> bool:
	return _bounds.has_point(cell)


func bounds() -> Rect2i:
	return _bounds


# Returns the ramp size (in half-steps) for this cell:
#   0 for flats, unknown cells, or non-walkable cells
#   1 for half-height ramps (HALF_SLOPE_*, HALF_STAIR_*)
#   2 for full-height ramps (SLOPE_*, STAIR_*)
func ramp_size(cell: Vector2i) -> int:
	var t := _get_raw(cell)
	if t == null:
		return 0
	return t.altitude_high - t.altitude_low


func layer_of(cell: Vector2i) -> TileMapLayer:
	var t := _get_raw(cell)
	if t == null:
		return null
	return t.layer


# Roughness of the winning tile at `cell` (from the "roughness" custom_data
# layer on the tileset). 0.0 when: the cell has no tile, no tile_data, the
# tileset lacks the "roughness" layer, or the value is unset.
#
# Used by shadow shaders to scale vertical-displacement noise. Float custom
# data defaults to 0.0 for unset tiles, so adding the layer to a tileset is
# safe without immediately authoring every tile.
func roughness_at(cell: Vector2i) -> float:
	var t := _get_raw(cell)
	if t == null or t.layer == null:
		return 0.0
	var data := t.layer.get_cell_tile_data(cell)
	if data == null:
		return 0.0
	var tile_set := t.layer.tile_set
	var rough_id := tile_set.get_custom_data_layer_by_name("roughness")
	if rough_id < 0:
		return 0.0
	var v: Variant = data.get_custom_data_by_layer_id(rough_id)
	if v is float:
		return v
	if v is int:
		return float(v)
	return 0.0


func layers() -> Array[TileMapLayer]:
	return _layers.duplicate()


# Read-only view of the underlying layers array. For hot callers (per-frame
# / per-shadow scans) that just iterate without mutating. Callers MUST NOT
# mutate the returned array; use `layers()` if a copy is needed.
func layers_readonly() -> Array[TileMapLayer]:
	return _layers


func layer_altitude(layer: TileMapLayer) -> int:
	return _layer_altitudes.get(layer, 0)


func altitudes_desc() -> Array[int]:
	return _altitudes_desc


func walkable_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if _bounds.size.x <= 0 or _bounds.size.y <= 0:
		return out
	for y in _bounds.size.y:
		var row: Array = _tiles[y]
		for x in _bounds.size.x:
			var t: CellData = row[x]
			if t != null and t.walkable:
				out.append(Vector2i(x + _bounds.position.x, y + _bounds.position.y))
	return out


# Altitude at the edge of `cell` facing `dir` (half-steps, int).
# For flats: exit == enter == altitude_low (== altitude_high).
# For ramps: depends on whether dir matches the rise direction.
func exit_altitude(cell: Vector2i, dir: Vector2i) -> int:
	var t := _get_raw(cell)
	if t == null or not t.walkable:
		return -9999
	if t.rise_dir == Vector2i.ZERO:
		return t.altitude_low
	if dir == t.rise_dir:
		return t.altitude_high
	if dir == -t.rise_dir:
		return t.altitude_low
	return -9999  # perpendicular exit — forbidden


# Altitude at the edge of `cell` when entered from step direction `from_dir`.
# `from_dir` is the step vector (to - from) that brought the agent into cell.
func enter_altitude(cell: Vector2i, from_dir: Vector2i) -> int:
	var t := _get_raw(cell)
	if t == null or not t.walkable:
		return -9999
	if t.rise_dir == Vector2i.ZERO:
		return t.altitude_low
	if from_dir == t.rise_dir:
		return t.altitude_low
	if from_dir == -t.rise_dir:
		return t.altitude_high
	return -9999


# True iff an agent can step from `from` to `to` along 4-connected axis.
func can_transition(from: Vector2i, to: Vector2i) -> bool:
	if not is_walkable(from) or not is_walkable(to):
		return false
	var dir: Vector2i = to - from
	if abs(dir.x) + abs(dir.y) != 1:
		return false

	# Traversal-edge override (ladders): if a structure has declared a
	# walkable edge between these two 4-connected cells, skip the shape-based
	# altitude check entirely. Shape-based transitions still apply on every
	# other edge of the same cell.
	if has_traversal_edge(from, to):
		return true

	if _edges_share_altitude(from, dir, to):
		return true

	# Scramble: foot-climb a small ledge between two flats, no ladder needed.
	# Allowed when both endpoints are flats and the gap is 0 < |Δalt| <=
	# _SCRAMBLE_MAX_DELTA (one full cube). The mover plays it slower than a
	# ladder (see classify_step / Player). Taller gaps still need a ladder.
	var tf := _get_raw(from)
	var tt := _get_raw(to)
	if tf != null and tt != null and tf.rise_dir == Vector2i.ZERO and tt.rise_dir == Vector2i.ZERO:
		var delta: int = absi(tf.altitude_low - tt.altitude_low)
		if delta > 0 and delta <= _SCRAMBLE_MAX_DELTA:
			return true

	return false


# Do the `dir`-facing edge of `from` and the facing edge of `to` meet at a
# common altitude?
#
# The same question _edge_altitudes answers, without building the two Arrays to
# answer it. Each edge exposes at most TWO altitudes (a flat exposes one; a ramp
# exposes low and high on its perpendicular edges), so the whole intersection is
# four integer comparisons — against two typed-Array allocations per call, which
# measured can_transition at 5.2 us, four times is_walkable's 1.2 us.
#
# _edge_altitudes stays: it is the readable form of this rule, it is what
# dump_pathfinder.gd prints when a transition needs explaining, and both are
# covered by the same tests.
func _edges_share_altitude(from: Vector2i, dir: Vector2i, to: Vector2i) -> bool:
	var tf := _get_raw(from)
	if tf == null or not tf.walkable:
		return false
	var tt := _get_raw(to)
	if tt == null or not tt.walkable:
		return false

	# -1 in the `hi` slot means "this edge exposes one altitude only".
	var f_lo: int = tf.altitude_low
	var f_hi: int = -9999
	if tf.rise_dir != Vector2i.ZERO:
		if dir == tf.rise_dir:
			f_lo = tf.altitude_high
		elif dir != -tf.rise_dir:
			f_hi = tf.altitude_high  # perpendicular: both ends exposed

	var enter_dir := -dir
	var t_lo: int = tt.altitude_low
	var t_hi: int = -9999
	if tt.rise_dir != Vector2i.ZERO:
		if enter_dir == tt.rise_dir:
			t_lo = tt.altitude_high
		elif enter_dir != -tt.rise_dir:
			t_hi = tt.altitude_high

	if f_lo == t_lo or (t_hi != -9999 and f_lo == t_hi):
		return true
	if f_hi != -9999 and (f_hi == t_lo or (t_hi != -9999 and f_hi == t_hi)):
		return true
	return false


# Classify a single legal 4-connected step into a StepKind. The pathfinder uses
# this to weight route cost; the player uses it to pick step duration and visual
# style. Callers guarantee the step is a legal transition (came from find_path /
# a confirmed path), so this does no walkability re-validation.
func classify_step(from: Vector2i, to: Vector2i) -> int:
	if has_traversal_edge(from, to):
		return StepKind.LADDER
	var tf := _get_raw(from)
	var tt := _get_raw(to)
	if tf == null or tt == null:
		return StepKind.FLAT
	var dir: Vector2i = to - from
	var from_ramp: bool = tf.rise_dir != Vector2i.ZERO
	var to_ramp: bool = tt.rise_dir != Vector2i.ZERO
	# Side-step: perpendicular to a ramp's rise on either the entered or the
	# exited cell. (dir perpendicular to rise == dir is neither +rise nor -rise.)
	if to_ramp and dir != tt.rise_dir and dir != -tt.rise_dir:
		return StepKind.RAMP_SIDE
	if from_ramp and dir != tf.rise_dir and dir != -tf.rise_dir:
		return StepKind.RAMP_SIDE
	if from_ramp or to_ramp:
		return StepKind.RAMP_AXIS
	if tf.altitude_low != tt.altitude_low:
		return StepKind.SCRAMBLE
	return StepKind.FLAT


## How long one step of `kind` takes, in REAL seconds (movement is real-time —
## deliberately unscaled by TimeManager.time_scale). Extracted from the player's
## step machinery so the balance simulator's bot pays exactly the player's
## travel times; Player._begin_next_step calls this with its own exports.
## `alt_delta` is |altitude_center(to) - altitude_center(from)| in half-steps.
static func step_duration_for(kind: int, alt_delta: float, base: float,
		climb_mult: float, scramble_mult: float) -> float:
	match kind:
		StepKind.LADDER:
			# Ladder height (in full cubes) = |altitude delta| / 2. Ladders are
			# validated to integer-cube heights; clamp to >=1 so a degenerate
			# 0-delta edge still takes one climb step's worth of time.
			return base * climb_mult * maxf(alt_delta / 2.0, 1.0)
		StepKind.SCRAMBLE:
			# No-ladder ledge climb: scales with height, no clamp — a half-step
			# ledge → 2× a step, a full cube → 4×. Double the cost of the same
			# height on a ladder.
			return base * scramble_mult * (alt_delta / 2.0)
		StepKind.RAMP_SIDE:
			# Onto/off a ramp from the side: flat 2× (same as a 1-cube ladder).
			return base * climb_mult
		_:
			return base


# ----------------------------------------------------------------------------
# Traversal edges (ladders, future: teleporters, etc.)
# ----------------------------------------------------------------------------
#
# Bidirectional edges between 4-connected cells that bypass shape/altitude
# checks. Owner (Ladder) registers on build, removes on despawn. Edges live
# on the grid and are re-applied by Pathfinder after rebuild.

var _traversal_edges: Dictionary = {}  # Vector2i -> Dictionary[Vector2i, bool]


func add_traversal_edge(a: Vector2i, b: Vector2i) -> void:
	_add_edge_one_way(a, b)
	_add_edge_one_way(b, a)
	structure_version += 1


func remove_traversal_edge(a: Vector2i, b: Vector2i) -> void:
	_remove_edge_one_way(a, b)
	_remove_edge_one_way(b, a)
	structure_version += 1


func clear_traversal_edges() -> void:
	_traversal_edges.clear()
	structure_version += 1


func _add_edge_one_way(a: Vector2i, b: Vector2i) -> void:
	var s: Dictionary = _traversal_edges.get(a, {})
	s[b] = true
	_traversal_edges[a] = s


func _remove_edge_one_way(a: Vector2i, b: Vector2i) -> void:
	if not _traversal_edges.has(a):
		return
	var s: Dictionary = _traversal_edges[a]
	s.erase(b)
	if s.is_empty():
		_traversal_edges.erase(a)


func has_traversal_edge(a: Vector2i, b: Vector2i) -> bool:
	if not _traversal_edges.has(a):
		return false
	return (_traversal_edges[a] as Dictionary).has(b)


# Valid altitudes at the `dir`-facing edge of `cell`. Empty means the edge is
# impassable (perpendicular exit off a full ramp, or non-walkable cell). For
# half-ramps, perpendicular edges expose BOTH low and high so neighbors on
# either altitude can step on/off from the sides.
#
# Using an outward-facing direction convention: for exits, pass the step dir;
# for entries, pass the negation of the step dir (the side the agent came
# from, seen from the destination cell).
func _edge_altitudes(cell: Vector2i, dir: Vector2i) -> Array[int]:
	var t := _get_raw(cell)
	if t == null or not t.walkable:
		return []
	if t.rise_dir == Vector2i.ZERO:
		return [t.altitude_low]
	if dir == t.rise_dir:
		return [t.altitude_high]
	if dir == -t.rise_dir:
		return [t.altitude_low]
	# Perpendicular edge: permissive for ALL ramps. A neighbor at the ramp's
	# low or high altitude can step on/off the side. (A neighbor at the
	# in-between odd altitude won't match — same limitation as before; rare,
	# since terrain abutting a full ramp sits at its low/high.) The mover times
	# these side-steps as a short climb — see classify_step.
	return [t.altitude_low, t.altitude_high]


# ----------------------------------------------------------------------------
# Cell geometry
# ----------------------------------------------------------------------------

## Distance in king's moves: 1 = one of the 8 cells around.
static func chebyshev(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))


## The square of cells within `radius` of `center`, itself included, row by row.
static func block_around(center: Vector2i, radius: int = 1) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for dy in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			out.append(center + Vector2i(dx, dy))
	return out


# ----------------------------------------------------------------------------
# Occupant registry (frailejones, rocks, bridge decks, ladders, ...)
# ----------------------------------------------------------------------------
#
# One occupant per cell. Multi-cell occupants (a bridge spanning N cells)
# register the same Node2D reference on every cell they cover; the registry
# treats those entries as independent claims. set_occupant rejects a second
# occupant on a cell that's already claimed by a DIFFERENT node (warns and
# returns false).
#
# `_occupants_by_kind` indexes by occupant_kind() so callers can ask "where
# are all the frailejones?" or "is there any rock at this cell?" without
# scanning every cell. Kept in sync with set_occupant / clear_occupant; do
# not mutate from outside.
#
# Occupants don't survive a fresh build(): _allocate_tiles fills _tiles with
# null. WorldOccupant.claim_cells renews each claim on Pathfinder.grid_rebuilt.

var _occupants_by_kind: Dictionary[StringName, Dictionary] = {}
# kind -> Dictionary[Vector2i, Node2D]


# Register `node` as the occupant of `cell`. Returns true on success, false
# when the cell is out of bounds, has no painted terrain, or already holds a
# different occupant (warned). Calling with the same node again is a no-op.
func set_occupant(cell: Vector2i, node: Node2D) -> bool:
	if node == null:
		return false
	var t := _get_raw(cell)
	if t == null:
		# No terrain at this cell. Procgen-driven occupants land here when the
		# generator placed a kind on an EMPTY cell — silently refuse rather
		# than crash.
		return false
	if t.occupant != null and t.occupant != node:
		# Ground cover yields to anything placed on it, and every plant to
		# something built (`is_displaceable`): released here and freed,
		# so the new claim lands in the SAME frame. This is the one eviction
		# point for every placer (plants, bridges, ladders, fences); the
		# action/validation layer decides whether the cell is offered at all,
		# the registry decides what happens to what was there.
		var old: Node2D = t.occupant
		if gives_way(old, _is_built(node)):
			clear_occupant(cell, old)
			old.queue_free()
		else:
			push_warning(
				"TileGrid.set_occupant: cell %s already occupied by %s; refusing to overwrite with %s."
				% [cell, t.occupant, node]
			)
			return false
	t.occupant = node
	var kind: StringName = _occupant_kind_of(node)
	if kind != &"":
		var by_cell: Dictionary = _occupants_by_kind.get_or_add(kind, {})
		by_cell[cell] = node
	structure_version += 1
	return true


# Clear the occupant from `cell`. When `node` is non-null, only clears if the
# stored occupant matches (so a dead node freeing late doesn't yank a fresh
# replacement). Always safe to call on an out-of-bounds / unpainted cell.
func clear_occupant(cell: Vector2i, node: Node2D = null) -> void:
	var t := _get_raw(cell)
	if t == null or t.occupant == null:
		return
	if node != null and t.occupant != node:
		return
	var kind: StringName = _occupant_kind_of(t.occupant)
	t.occupant = null
	if kind != &"" and _occupants_by_kind.has(kind):
		var by_cell: Dictionary = _occupants_by_kind[kind]
		by_cell.erase(cell)
		if by_cell.is_empty():
			_occupants_by_kind.erase(kind)
	structure_version += 1


func occupant_at(cell: Vector2i) -> Node2D:
	var t := _get_raw(cell)
	if t == null:
		return null
	return t.occupant


# Read-only view of every occupant of `kind` indexed by cell. Returns the
# live dict — do NOT mutate. Empty dict when no occupants of that kind exist.
func occupants_of_kind(kind: StringName) -> Dictionary:
	return _occupants_by_kind.get(kind, {})


## Whether something may be placed where `occupant` stands: on nothing at all, or on
## a plant that is freed to make room (set_occupant does the freeing). Planting
## clears ground cover only; building (`by_building`) clears any plant.
static func gives_way(occupant: Node2D, by_building: bool = false) -> bool:
	return occupant == null or (occupant.has_method(&"is_displaceable")
			and bool(occupant.call(&"is_displaceable", by_building)))


## Every cell that cannot be built on because of what stands there, as
## {Vector2i: true}. Wider than is_walkable's check: a bridge or a camera trap does
## not block movement but does hold its cell.
func held_cells() -> Dictionary:
	var out: Dictionary = {}
	for by_cell: Dictionary in _occupants_by_kind.values():
		for cell: Vector2i in by_cell:
			if not gives_way(by_cell[cell], true):
				out[cell] = true
	return out


static func _is_built(node: Node2D) -> bool:
	return node.has_method(&"is_built") and bool(node.call(&"is_built"))


static func _occupant_kind_of(node: Node2D) -> StringName:
	if node != null and node.has_method(&"occupant_kind"):
		return node.call(&"occupant_kind")
	return &""


# ----------------------------------------------------------------------------
# Test-only injection
# ----------------------------------------------------------------------------

## TEST-ONLY. Unit tests that exercise primitive queries without going through
## build() inject cells via this helper. Grows `_bounds` and reallocates
## `_tiles` as needed so tests don't have to manage bounds themselves.
func _test_put(cell: Vector2i, data: CellData) -> void:
	if _bounds.size.x <= 0 or _bounds.size.y <= 0:
		_bounds = Rect2i(cell, Vector2i(1, 1))
		_allocate_tiles(_bounds.size)
	elif not _bounds.has_point(cell):
		_expand_bounds_to_include(cell)
	_put_raw(cell, data)
	# Same reason build() bumps it: a test that paints a cell between two
	# queries must not be served Pathfinder's edges from before the paint.
	structure_version += 1


func _expand_bounds_to_include(cell: Vector2i) -> void:
	var new_min_x := mini(_bounds.position.x, cell.x)
	var new_min_y := mini(_bounds.position.y, cell.y)
	var new_max_x := maxi(_bounds.position.x + _bounds.size.x, cell.x + 1)
	var new_max_y := maxi(_bounds.position.y + _bounds.size.y, cell.y + 1)
	var new_bounds := Rect2i(
		Vector2i(new_min_x, new_min_y),
		Vector2i(new_max_x - new_min_x, new_max_y - new_min_y),
	)

	var new_tiles: Array[Array] = []
	new_tiles.resize(new_bounds.size.y)
	for y in new_bounds.size.y:
		var row: Array[CellData] = []
		row.resize(new_bounds.size.x)
		new_tiles[y] = row

	for y in _bounds.size.y:
		var old_row: Array = _tiles[y]
		var dst_y := y + (_bounds.position.y - new_bounds.position.y)
		var dst_row: Array = new_tiles[dst_y]
		var dst_x_off := _bounds.position.x - new_bounds.position.x
		for x in _bounds.size.x:
			dst_row[x + dst_x_off] = old_row[x]

	_bounds = new_bounds
	_tiles = new_tiles
