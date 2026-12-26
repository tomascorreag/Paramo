class_name TerrainSkirt
extends RefCounted

## Paints a paint-only rock cliff at the disc-carved south silhouette. For
## every non-EMPTY cell whose SW or SE face neighbor is EMPTY (or off-grid),
## this emits two passes:
##
##   1. Vertical cliff face DOWN at the lip cell's own coord, stacking rock
##      FULL_CUBEs at altitudes [c.altitude - 2 .. the floor]. This sits on
##      the same (x, y) as the playable lip cell and writes into in-grid
##      coordinates of the layer stack. Walkability stays
##      correct: positive-altitude paints overwrite cliff_back's biome-tier
##      cubes with rock at an existing in-grid coord (no new positions added,
##      the lip's own walkable cube above is unaffected); negative-altitude
##      paints land in cliff layers, which ProceduralWorld keeps out of
##      Pathfinder/LayerConfigurator wirings.
##
##   2. Skirt extending in the carved direction (DIR_SW or DIR_SE) into the
##      EMPTY area beyond the silhouette. Each skirt cell stacks rock cubes
##      from its top altitude down to the floor — both positive and
##      negative altitudes. Pathfinder pollution from synth-coord paints
##      into positive Ground layers is prevented at the TileGrid level:
##      ProceduralWorld sets `pathfinder.bounds_clip = Rect2i(0, 0, w, h)`
##      so cells outside the playable disc stay out of the walkability graph
##      regardless of how far Ground layers' used_rects extend. Per-row
##      cumulative drop + FastNoiseLite jitter shape the descent; rows
##      further from the lip drop less per step (when bottom < top),
##      producing a tapered ramp.
##
## Why iterate the disc-carved silhouette instead of literal grid edges:
## procedural maps almost never reach the literal y=height-1 / x=width-1 rows
## — the disc carves them away. The visual "south edge" of the playable area
## is the silhouette boundary inside the grid. Anchoring there (and emitting
## skirts INTO the EMPTY interior coords beyond) is what actually paints
## cliffs the player sees.
##
## Walkability invariant: non-walkability of the cliff is achieved structurally
## (cliff layers absent from Pathfinder/LayerConfigurator wirings), not via
## per-tile walkable=false. The rock FULL_CUBE atlas entry stays walkable
## everywhere it's used in the playable region.

# Custom-data layers read by _resolve_rock_block_tiles, so the skirt always paints
# whatever (coord, alternative) the artist marked walkable=false on the rock source:
# no hardcoded coord or alt id.
const _WALKABLE_LAYER: String = "walkable"
const _TILE_KIND_LAYER: String = "tile_kind"

var _grid: TerrainGrid
var _layers: Dictionary
var _params: TerrainGenerationParams
## Every {coord, alt} the skirt may paint. One entry today; a second non-walkable
## rock cube in the atlas gives the cliff variety with no code change.
var _blocks: Array = []
var _noise := FastNoiseLite.new()
var _floor_alt: int = 0


func _init(grid: TerrainGrid, layers_by_altitude: Dictionary, tile_set: TileSet,
		params: TerrainGenerationParams) -> void:
	_grid = grid
	_layers = layers_by_altitude
	_params = params
	if params.cliff_depth_steps <= 0 or params.cliff_skirt_rows <= 0:
		return
	_blocks = _resolve_rock_block_tiles(tile_set)
	if _blocks.is_empty():
		push_warning(
			"TerrainSkirt: no rock FULL_CUBE with walkable=false found in tile_set — "
			+ "skipping south cliff skirt. Mark a rock-source FULL_CUBE tile non-walkable."
		)
	# Decorrelated stream — different patterns per seed without lock-stepping
	# any other generator/painter noise field.
	_noise.seed = params.seed ^ 0x5C111F1F
	_noise.frequency = params.cliff_noise_frequency
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_floor_alt = -2 * params.cliff_depth_steps


## False when the params switch the skirt off, or no rock tile can stand in it.
func is_enabled() -> bool:
	return not _blocks.is_empty()


# Paints one row (all x at `y`) of the south-cliff skirt. For every non-EMPTY
# cell whose SW or SE face neighbor is carved away, stacks the lip-face rock
# column and the skirt ray in that direction. A cell can have both faces carved
# (south corner of the disc) — each is treated independently; the lip-face fill
# is idempotent rock cubes, so double-writing is harmless.
func paint_row(y: int) -> void:
	for x in _grid.width:
		var c: TerrainCell = _grid.at(x, y)
		if c.kind == TerrainCell.Kind.EMPTY:
			continue
		for d in [DiamondCompass.DIR_SW, DiamondCompass.DIR_SE]:
			if not _is_carved_neighbor(_grid, x, y, d):
				continue
			_stack_rock(Vector2i(x, y), c.altitude - 2)
			_paint_ray(Vector2i(x, y), d, c.altitude)


# Scans the rock source for every (atlas_coord, alternative) pair whose
# `walkable` custom_data is false AND whose `tile_kind` is FULL_CUBE. Returns
# an Array of {"coord": Vector2i, "alt": int} entries, in atlas scan order.
# Empty when the artist hasn't marked any rock cube non-walkable.
#
# Why scan: the painter previously assumed the non-walkable variant lived at
# `coord(FULL_CUBE)` with alt id 1. `TileKindIndex.coord(FULL_CUBE)` returns
# the first FULL_CUBE coord in atlas scan order, which is not necessarily
# (0,0). When it returned a different coord (0:2, 1:4, 1:6 — all walkable
# variants with no alt 1), the painter wrote a non-existent (coord, alt) pair
# and the editor rendered `!` placeholders.
#
# FULL_CUBE filter: keeps a designer from accidentally steering the cliff
# onto a non-walkable slope/wall and producing geometry-incoherent stacks.
# If the tile_kind layer is missing entirely, we fall back to "any
# non-walkable rock tile" rather than refusing.
static func _resolve_rock_block_tiles(tile_set: TileSet) -> Array:
	var out: Array = []
	var src: TileSetAtlasSource = tile_set.get_source(TileSlots.SOURCE_ROCK) as TileSetAtlasSource
	if src == null:
		return out
	var walk_layer_id: int = tile_set.get_custom_data_layer_by_name(_WALKABLE_LAYER)
	var kind_layer_id: int = tile_set.get_custom_data_layer_by_name(_TILE_KIND_LAYER)
	if walk_layer_id < 0:
		return out
	for i in src.get_tiles_count():
		var coord: Vector2i = src.get_tile_id(i)
		for j in src.get_alternative_tiles_count(coord):
			var alt: int = src.get_alternative_tile_id(coord, j)
			var data: TileData = src.get_tile_data(coord, alt)
			if data == null:
				continue
			var w: Variant = data.get_custom_data_by_layer_id(walk_layer_id)
			if not (w is bool) or w:
				continue
			if kind_layer_id >= 0:
				var k: Variant = data.get_custom_data_by_layer_id(kind_layer_id)
				if k != "FULL_CUBE":
					continue
			out.append({"coord": coord, "alt": alt})
	return out


# Picks one of the discovered non-walkable rock variants by hashing the
# painted cell's (x, y, altitude, seed). Deterministic per (seed, position),
# so the same map always renders the same way — and a stable seed reproduces
# the exact cliff art across runs. Single-entry input (today's case) collapses
# to a no-op.
static func _pick_rock_block(blocks: Array, pos: Vector2i, alt: int, seed: int) -> Dictionary:
	if blocks.size() == 1:
		return blocks[0]
	var h: int = hash([pos.x, pos.y, alt, seed, 0x52434B5F]) & 0x7FFFFFFF
	return blocks[h % blocks.size()]


# True iff the face neighbor at `(x, y) + d` is off-grid OR EMPTY (i.e., the
# disc was carved on that side). The painter uses this to find south-facing
# silhouette cells regardless of where the disc sits in the grid.
static func _is_carved_neighbor(grid: TerrainGrid, x: int, y: int, d: Vector2i) -> bool:
	var n: TerrainCell = grid.at_or_null(x + d.x, y + d.y)
	return n == null or n.kind == TerrainCell.Kind.EMPTY


# Stacks rock FULL_CUBEs at `pos` from `top_alt` down to the floor (inclusive
# of both ends), stepping by -2. Each cube independently picks one of the
# non-walkable rock variants in `blocks` (deterministic hash on pos+alt+seed),
# so a 2-row vertical stack with two variants in the atlas naturally shows
# two different rock textures. With a single variant in the atlas (today's
# case) every cube collapses to that same tile. Cubes never enter the
# walkability graph because every block in `blocks` has walkable=false; the
# lip's TOP cube is still painted by the regular ground pass on the layer
# above and stays walkable via "tallest wins" merge. Altitudes whose layer
# is absent from the layer stack are silently skipped.
func _stack_rock(pos: Vector2i, top_alt: int) -> void:
	var alt: int = top_alt
	while alt >= _floor_alt:
		var layer: TileMapLayer = _layers.get(alt, null)
		if layer != null:
			var pick: Dictionary = _pick_rock_block(_blocks, pos, alt, _params.seed)
			layer.set_cell(pos, TileSlots.SOURCE_ROCK, pick["coord"], pick["alt"])
		alt -= 2


# Skirt ray extends in `direction` for `cliff_skirt_rows` steps. Per-row cumulative drop is
# linearly interpolated from `cliff_drop_per_row_top` (near the lip) to
# `cliff_drop_per_row_bottom` (far edge); per-cell altitude jittered by noise.
# Each skirt cell stacks rock FULL_CUBEs from its top altitude down to
# the floor, painting at both positive and negative altitudes — the
# Pathfinder bounds_clip set by ProceduralWorld keeps the synth coords out
# of the walkability graph despite landing in Ground layers' used_rects.
func _paint_ray(anchor_pos: Vector2i, direction: Vector2i, edge_alt: int) -> void:
	var rows: int = _params.cliff_skirt_rows
	var top: float = float(_params.cliff_drop_per_row_top)
	var bottom: float = float(_params.cliff_drop_per_row_bottom)
	var cumulative: float = 0.0
	for step in range(1, rows + 1):
		var t: float = 0.0
		if rows > 1:
			t = float(step - 1) / float(rows - 1)
		cumulative += lerpf(top, bottom, t)
		var synth_pos: Vector2i = anchor_pos + direction * step
		var noise_sample: float = _noise.get_noise_2d(float(synth_pos.x), float(synth_pos.y))
		var jitter: float = noise_sample * _params.cliff_noise_amplitude
		var cell_top_f: float = float(edge_alt) - cumulative + jitter
		var cell_top: int = _snap_even_int(cell_top_f)
		# Cap top strictly below the lip altitude (otherwise the skirt cell
		# would visually rise above the playable lip and break the silhouette)
		# and at-or-above the floor (cubes below it have no layer).
		var hi: int = edge_alt - 2
		if cell_top > hi:
			cell_top = hi
		if cell_top < _floor_alt:
			cell_top = _floor_alt
		_stack_rock(synth_pos, cell_top)


# Rounds `f` to the nearest even integer (half-step quantization). The
# generator uses the same convention; matching it here keeps cliff altitudes
# consistent with grid altitudes for any future system that compares them.
static func _snap_even_int(f: float) -> int:
	var r: int = int(roundf(f))
	if (r & 1) != 0:
		# Round half-toward-zero on ties. Direction doesn't matter for noise
		# jitter — picking a consistent rule just keeps output reproducible.
		if f >= 0.0:
			r -= 1
		else:
			r += 1
	return r
