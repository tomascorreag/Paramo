class_name TerrainPainter
extends RefCounted

# ============================================================================
# TerrainPainter
# ============================================================================
#
# Pure translation: TerrainGrid → TileMapLayer.set_cell calls. Contains zero
# generation logic. Given a resolved abstract grid plus the layer stack and
# tileset, paints every cell on the correct layer with the correct atlas
# source / coord / alternative. One instance is one paint job.
#
# Which variant of a tile a cell gets is TileVariantPicker's; the rock cliff below
# the map's south edge is TerrainSkirt's.
#
# Source ID convention (matches resources/tiles/base_tileset.tres):
#   GRASS  → 0
#   DIRT   → 2
#   ROCK   → 5    (only FULL_CUBE painted; falls back to grass for other shapes)
#   SNOW   → 4    (same fallback)
#   WATER  → 3
#
# Slope tiles paint on the LOW-end layer (per tile_grid.gd convention) — the
# painter reads `cell.altitude` directly because the generator stores the LOW
# altitude there for SLOPE_* cells.
# ============================================================================


# Water alternative_tile mapping. Indexed by direction → alt id painted in
# resources/tiles/base_tileset.tres on tile (0,0) of the water source:
#   alt 0 = still
#   alt 1 = NE
#   alt 2 = SE
#   alt 3 = SW
#   alt 4 = NW
const _WATER_ALT_STILL: int = 0
const _WATER_ALT_NE: int = 1
const _WATER_ALT_SE: int = 2
const _WATER_ALT_SW: int = 3
const _WATER_ALT_NW: int = 4


# ----------------------------------------------------------------------------
# Public entry
# ----------------------------------------------------------------------------

# The playable grid is painted row by row (GROUND), then the south-cliff skirt row
# by row (SKIRT). Splitting on rows lets a caller spread the work across frames;
# the output does not depend on how it was split, because the order never changes
# (TileVariantPicker's clumping depends on it).
enum _Phase { GROUND, SKIRT, DONE }

var _grid: TerrainGrid
## Altitude (int half-steps) -> TileMapLayer.
var _layers: Dictionary
## One TileKindIndex per source painted from.
var _indices: Dictionary[int, TileKindIndex] = {}
var _picker: TileVariantPicker
var _skirt: TerrainSkirt
## Altitude -> biome bands, for the tiers of a cliff's back wall.
var _thresholds: Array
var _phase: _Phase = _Phase.GROUND
var _y: int = 0
## Altitudes already warned about, so a misconfigured layer stack says it once
## each and not once per cell.
var _warned_altitudes: Dictionary = {}


## Paint the whole grid in one call. For where blocking is fine: the CLI bakers and
## the sim. `layers_by_altitude` maps altitude (int half-steps) → TileMapLayer; the
## caller supplies it so the painter needn't know the layer-naming scheme.
static func paint(
	grid: TerrainGrid,
	layers_by_altitude: Dictionary,
	tile_set: TileSet,
	params: TerrainGenerationParams,
) -> void:
	TerrainPainter.new(grid, layers_by_altitude, tile_set, params).step(0x7FFFFFFF)


## Start a paint job: clears the target layers and resolves everything a cell
## needs. Then call step() until it returns true.
func _init(
	grid: TerrainGrid,
	layers_by_altitude: Dictionary,
	tile_set: TileSet,
	params: TerrainGenerationParams,
) -> void:
	if tile_set == null or params == null:
		push_error("TerrainPainter: tile_set and params are both required.")
		_phase = _Phase.DONE
		return
	_grid = grid
	_layers = layers_by_altitude
	for src: int in [TileSlots.SOURCE_GRASS, TileSlots.SOURCE_DIRT, TileSlots.SOURCE_WATER, TileSlots.SOURCE_SNOW, TileSlots.SOURCE_ROCK]:
		_indices[src] = TileKindIndex.new(tile_set, src)
	_picker = TileVariantPicker.new(_indices, params)
	_skirt = TerrainSkirt.new(grid, layers_by_altitude, tile_set, params)
	_thresholds = params.resolve_biome_thresholds()
	# Re-runs must not leave stale tiles.
	for layer: TileMapLayer in layers_by_altitude.values():
		if layer != null:
			layer.clear()


## Paint up to `max_rows` more rows; true once the job is finished. A small budget
## with an `await get_tree().process_frame` between calls spreads it across frames
## (ProceduralWorld's startup).
func step(max_rows: int) -> bool:
	var painted: int = 0
	while painted < max_rows and _phase != _Phase.DONE:
		if _y >= _grid.height:
			_y = 0
			_phase = _Phase.SKIRT if _phase == _Phase.GROUND and _skirt.is_enabled() \
					else _Phase.DONE
			continue
		if _phase == _Phase.GROUND:
			_paint_ground_row(_y)
		else:
			_skirt.paint_row(_y)
		_y += 1
		painted += 1
	return _phase == _Phase.DONE


## Coarse 0..1 completion for a loading bar: two equal passes, ground and skirt.
func progress() -> float:
	if _phase == _Phase.DONE:
		return 1.0
	var done: int = _y + (_grid.height if _phase == _Phase.SKIRT else 0)
	return clampf(float(done) / float(maxi(_grid.height * 2, 1)), 0.0, 1.0)


# ----------------------------------------------------------------------------
# Per-cell paint
# ----------------------------------------------------------------------------

func _paint_ground_row(y: int) -> void:
	for x in _grid.width:
		var c: TerrainCell = _grid.at(x, y)
		if c.kind != TerrainCell.Kind.EMPTY:
			_paint_cell(Vector2i(x, y), c)


func _paint_cell(pos: Vector2i, c: TerrainCell) -> void:
	var layer: TileMapLayer = _layers.get(c.altitude, null)
	if layer == null:
		if not _warned_altitudes.has(c.altitude):
			_warned_altitudes[c.altitude] = true
			push_warning(
				"TerrainPainter: no layer registered for altitude %d (first cell %s) — skipping further cells at this altitude."
				% [c.altitude, pos]
			)
		return

	match c.kind:
		TerrainCell.Kind.GROUND:
			_paint_ground(layer, pos, c)
			# A GROUND cell's cube only renders at one altitude. When a face
			# neighbor sits more than one cube below, the cliff face exposes
			# a void on the layers between this cell's altitude and the
			# neighbor's. Stack biome-matched FULL_CUBEs at this cell's coord
			# down to (lowest neighbor + 2) to fill that void.
			_paint_ground_cliff_back(pos, c)
		TerrainCell.Kind.WATER:
			_paint_water(layer, pos, c)
			# Water shader is semi-transparent. Fill the volume directly under
			# the water surface with dirt (floor + back walls on NE/NW only)
			# so the basin reads visually instead of looking like void.
			_paint_underwater_fill(pos, c.altitude, c.shore_mask)
		TerrainCell.Kind.WATERFALL:
			_paint_waterfall_column(pos, c)
			# Waterfall column covers the cliff's wall face on layers
			# [c.altitude - drop_height + 2 .. c.altitude]. The basin (the
			# floor of the drop) sits one tier below the bottommost fall tile,
			# i.e. at c.altitude - drop_height, and would render as void if
			# left unpainted.
			var basin_alt: int = c.altitude - c.drop_height
			var lower_layer: TileMapLayer = _layers.get(basin_alt, null)
			if lower_layer != null:
				_paint_under_waterfall(lower_layer, pos, c)
				# Underwater fill UNDER the basin water (basin_alt - 2 floor +
				# NE/NW back walls). The wall stack already handles arbitrary
				# bank heights, so this works for any drop_height.
				var basin_mask: int = _basin_shore_mask(pos, basin_alt)
				_paint_underwater_fill(pos, basin_alt, basin_mask)
		_:
			pass


func _paint_ground(layer: TileMapLayer, pos: Vector2i, c: TerrainCell) -> void:
	var primary_src: int = _source_for_biome(c.biome)
	var kind: StringName = _ground_shape_to_kind(c.ground_shape)
	var src: int = primary_src
	var idx: TileKindIndex = _indices[src]
	# Fallback chain when the biome's source doesn't paint this kind:
	#   1. Stay on the biome's source but substitute FULL_CUBE — preserves
	#      biome look at the cost of slope geometry (a SLOPE_SE on rock
	#      becomes a rock cube; the cliff reads as a step instead of a ramp,
	#      but no grass leaks into rocky terrain).
	#   2. If the biome's source has no FULL_CUBE either, fall through to the
	#      grass source for the original kind — geometry-correct but biome-
	#      incorrect. This is a true degenerate case and a sign the biome's
	#      atlas is incomplete (every painted source SHOULD have FULL_CUBE).
	if not idx.has(kind):
		if idx.has(TileSlots.FULL_CUBE):
			kind = TileSlots.FULL_CUBE
		else:
			src = TileSlots.SOURCE_GRASS
			idx = _indices[src]
	if not idx.has(kind):
		push_warning(
			"TerrainPainter: tile_kind '%s' missing on source %d AND grass fallback — skipping cell %s."
			% [kind, primary_src, pos]
		)
		return
	var coord: Vector2i = idx.coord(kind)
	coord = _picker.pick_surface(src, kind, coord, c.altitude, pos, c.biome)
	layer.set_cell(pos, src, coord, 0)


# Stacks biome-matched FULL_CUBE tiles at `pos` from `c.altitude - 2` down to
# the highest layer above the lowest face neighbor. Without this, a 4-cube
# plateau next to a 0-cube basin would render as a single floating cube with
# 3 cubes of void below it on the cliff face. Mirrors the back-wall stacking
# done by `_paint_underwater_fill` for waterfall basins, but applies to bare
# GROUND cliffs (no adjacent water).
#
# For waterfall-adjacent plateaus, this paints first, then `_paint_underwater_fill`
# overpaints with dirt — same shape, harmless overwrite, dirt wins (matching the
# established underwater-fill convention for water-side back walls).
func _paint_ground_cliff_back(pos: Vector2i, c: TerrainCell) -> void:
	var min_alt: int = c.altitude
	for d: Vector2i in DiamondCompass.FACE_DIRS:
		var n: Vector2i = pos + d
		var nc: TerrainCell = _grid.at_or_null(n.x, n.y)
		if nc == null:
			continue
		if nc.kind == TerrainCell.Kind.EMPTY:
			continue
		if nc.altitude < min_alt:
			min_alt = nc.altitude
	if min_alt >= c.altitude - 2:
		return
	var stop_alt: int = min_alt + 2
	# Resolve the source per stack tier so a tall cliff transitions through
	# biome bands (e.g. SNOW lip → ROCK → DIRT → GRASS at the basin), instead
	# of painting the entire column in the surface biome. This mirrors the
	# generator's altitude→biome mapping but without the per-cell noise
	# perturbation, which we don't have access to for cliff-back layers.
	var alt: int = c.altitude - 2
	while alt >= stop_alt:
		var layer: TileMapLayer = _layers.get(alt, null)
		if layer != null:
			var tier_biome: int = _biome_for_altitude_band(alt)
			# Snow only paints at the surface tier — any cliff-back tier that
			# would otherwise resolve to snow is demoted to rock so the column
			# under a snow cap reads as rocky peak with a thin snow layer on
			# top, not a solid block of snow. Surface paint (`_paint_ground`)
			# is unaffected; this loop only runs strictly below the surface.
			if tier_biome == TerrainCell.Biome.SNOW:
				tier_biome = TerrainCell.Biome.ROCK
			var src: int = _source_for_biome(tier_biome)
			var idx: TileKindIndex = _indices[src]
			if not idx.has(TileSlots.FULL_CUBE):
				src = TileSlots.SOURCE_GRASS
				idx = _indices[src]
			if idx.has(TileSlots.FULL_CUBE):
				var coord: Vector2i = idx.coord(TileSlots.FULL_CUBE)
				layer.set_cell(pos, src, _picker.pick_stacked(
						src, TileSlots.FULL_CUBE, coord, alt, pos, tier_biome), 0)
		alt -= 2


# Resolves the biome for a cliff-back tier from the band thresholds (no
# noise — cliff-back paint doesn't have access to the generator's biome
# noise field, so band boundaries on cliff faces are sharp horizontal lines
# even when surface tiles next to them are biome-jittered. Designer can
# lower biome_noise_amplitude to minimize visible mismatch at cliff lips,
# or accept the seam as a stylistic break between surface and cliff).
func _biome_for_altitude_band(alt: int) -> int:
	var a: float = float(alt)
	for entry in _thresholds:
		if a < entry[0]:
			return entry[1]
	return _thresholds.back()[1]


func _paint_water(layer: TileMapLayer, pos: Vector2i, c: TerrainCell) -> void:
	var kind: StringName = _shore_kind_for_mask(c.shore_mask)
	# Universal fallback: any unpainted tile_kind defaults to WATER_FLAT,
	# preserving the cell's flow direction via the water-flow alternatives
	# painted on WATER_FLAT.
	_set_water_cell(layer, pos, kind, c.water_flow)


func _paint_waterfall_column(pos: Vector2i, c: TerrainCell) -> void:
	# Stacked waterfall: one tile per altitude tier from the highest lip down
	# to the basin+2 row.
	#
	# Single-face fall (fall_rise_dir_b == ZERO):
	#   - drop_height == 2  → FALL_*_BOTH single tile (lip + splash)
	#   - drop_height >= 4  → FALL_*_TOP at the lip, FALL_*_BOTTOM at basin+2,
	#                         FALL_*_NONE for any tier in between
	#
	# Corner fall (fall_rise_dir_b != ZERO):
	#   - Tiers where BOTH faces have water → single FALL_NENW tile
	#   - Tiers above the shorter face's lip (asymmetric drops) → solo face
	#     uses the existing FALL_*_TOP/NONE family for the taller column
	#   - Both faces share the basin at altitude - drop_height; lip_b is
	#     basin + drop_height_b (may differ from altitude / lip_a)
	var rise_a: Vector2i = c.fall_rise_dir
	var rise_b: Vector2i = c.fall_rise_dir_b
	var has_b: bool = rise_b != Vector2i.ZERO
	var basin: int = c.altitude - c.drop_height
	var lip_a: int = c.altitude
	var lip_b: int = basin + c.drop_height_b
	var bottom: int = basin + 2
	var top: int = maxi(lip_a, lip_b) if has_b else lip_a
	var alt: int = top
	while alt >= bottom:
		var a_active: bool = alt <= lip_a
		var b_active: bool = has_b and alt <= lip_b
		var kind: StringName = &""
		var flow: Vector2i = - rise_a
		if a_active and b_active:
			kind = TileSlots.FALL_NENW
		elif a_active:
			kind = _fall_kind_for_rise_and_position(
				rise_a, _fall_position_for(alt, lip_a, basin, c.drop_height)
			)
		elif b_active:
			kind = _fall_kind_for_rise_and_position(
				rise_b, _fall_position_for(alt, lip_b, basin, c.drop_height_b)
			)
			flow = - rise_b
		var layer: TileMapLayer = _layers.get(alt, null)
		if layer != null:
			_set_water_cell(layer, pos, kind, flow)
		alt -= 2


# Resolves the TOP/BOTTOM/BOTH/NONE position suffix for one face of a
# waterfall column. `lip` and `drop` describe THAT face's column; `basin` is
# shared. drop == 2 collapses to BOTH (single-tile fall). For taller columns,
# lip → TOP, basin+2 → BOTTOM, anything between → NONE.
static func _fall_position_for(alt: int, lip: int, basin: int, drop: int) -> StringName:
	if drop == 2:
		return &"BOTH"
	if alt == lip:
		return &"TOP"
	if alt == basin + 2:
		return &"BOTTOM"
	return &"NONE"


# Shared painter for any water/waterfall cell. Tries `kind` first; if not
# painted on the water source, falls back to WATER_FLAT. WATER_FLAT is painted
# with the flow alternative so direction is preserved across the fallback.
# Specific shore variants (EDGE_*/CORNER_*/INNER_*/FALL_*) are painted with
# alt 0 — they're single-alternative tiles.
func _set_water_cell(layer: TileMapLayer, pos: Vector2i, kind: StringName, flow: Vector2i) -> void:
	var idx: TileKindIndex = _indices[TileSlots.SOURCE_WATER]
	var resolved: StringName = kind
	if not idx.has(resolved):
		resolved = TileSlots.WATER_FLAT
	if not idx.has(resolved):
		push_warning(
			"TerrainPainter: WATER_FLAT not painted on water source — skipping %s." % pos
		)
		return
	var coord: Vector2i = idx.coord(resolved)
	var alt_id: int = 0
	if resolved == TileSlots.WATER_FLAT:
		alt_id = _water_alt_for_flow(flow)
	layer.set_cell(pos, TileSlots.SOURCE_WATER, coord, alt_id)


# Paints the floor under a waterfall — flowing water on the lower layer at
# the same grid coord. Without this the cliff basin renders as void because
# the waterfall tile only occupies the upper cube's side face.
#
# The basin lives at altitude T-2 (one tier below the waterfall). The cliff
# side (= rise_dir) is intentionally NOT marked as shore — that face is already
# covered by the waterfall paint above, so a corner tile would double-render.
# Only the lateral bank gets the shore decoration: a single EDGE_* tile on
# whichever side the river bank sits. If both lateral sides are banks (a
# 1-wide drop) we pick one arbitrarily; if neither is (a 3+-wide drop with
# water siblings on both sides) we fall back to flat water.
func _paint_under_waterfall(lower_layer: TileMapLayer, pos: Vector2i, c: TerrainCell) -> void:
	var basin_alt: int = c.altitude - c.drop_height
	var mask: int = _basin_shore_mask(pos, basin_alt)
	var kind: StringName = _basin_kind_for_mask(mask, c.fall_rise_dir, c.fall_rise_dir_b)
	# Basin flow follows the primary face (the secondary face's walker
	# terminates on corner upgrade, so primary's continuation owns the basin).
	var flow: Vector2i = -c.fall_rise_dir
	_set_water_cell(lower_layer, pos, kind, flow)


# Computes a 4-bit face-shore mask for the basin under a waterfall. A
# neighboring grid cell counts as OPEN WATER iff its surface is at the basin's
# altitude, or below it (the river going over the next fall). Anything else
# (off-grid, GROUND, EMPTY, the higher water that falls in here) is treated as
# land. That last case is what puts dirt behind a fall: the water art is
# translucent, and without it the sky shows through.
func _basin_shore_mask(pos: Vector2i, basin_alt: int) -> int:
	var mask: int = 0
	for i in DiamondCompass.FACE_DIRS.size():
		var n: Vector2i = pos + DiamondCompass.FACE_DIRS[i]
		if not _basin_neighbor_is_basin_water(n, basin_alt):
			mask |= DiamondCompass.FACE_BITS[i]
	return mask


func _basin_neighbor_is_basin_water(pos: Vector2i, basin_alt: int) -> bool:
	var nc: TerrainCell = _grid.at_or_null(pos.x, pos.y)
	return nc != null and nc.is_water() and nc.water_level() <= basin_alt


# Basin-specific shore resolver. The cliff face is rendered by the waterfall
# tile on the upper layer, so we strip the cliff direction from the mask and
# then resolve to a single EDGE_* tile pointing at the river bank. No corner
# tiles — the basin shows at most one shore edge. For corner falls (two
# perpendicular cliff faces), strip both rise directions.
static func _basin_kind_for_mask(
	mask: int,
	rise_dir: Vector2i,
	rise_dir_b: Vector2i = Vector2i.ZERO,
) -> StringName:
	var face: int = mask & 0xF
	face &= ~DiamondCompass.face_bit_for_dir(rise_dir)
	if rise_dir_b != Vector2i.ZERO:
		face &= ~DiamondCompass.face_bit_for_dir(rise_dir_b)
	if face == 0:
		return TileSlots.WATER_FLAT
	if face == 1: return TileSlots.EDGE_NE
	if face == 2: return TileSlots.EDGE_NW
	if face == 4: return TileSlots.EDGE_SE
	if face == 8: return TileSlots.EDGE_SW
	# 1-wide drop: lateral banks on opposite face neighbors. After stripping
	# the cliff face(s), banks land on NW+SE for an NE-rise or NE+SW for an
	# NW-rise — exactly the two channel tiles. Basin flow is -fall_rise_dir
	# (SW for NE-rise, SE for NW-rise), matching the channel art's drawn flow.
	if face == 6: return TileSlots.EDGE_NW_SE # banks NW+SE, channel NE-SW
	if face == 9: return TileSlots.EDGE_NE_SW # banks NE+SW, channel NW-SE
	# Remaining multi-bit cases (3-sided, adjacent pair after partial strip).
	# Pick the first bank by deterministic priority so paints stay stable.
	if face & 2: return TileSlots.EDGE_NW
	if face & 4: return TileSlots.EDGE_SE
	if face & 8: return TileSlots.EDGE_SW
	if face & 1: return TileSlots.EDGE_NE
	return TileSlots.WATER_FLAT


# ----------------------------------------------------------------------------
# Underwater fill (dirt floor + back walls beneath water surfaces)
# ----------------------------------------------------------------------------

# Paints a dirt floor directly under a water-surface cell, plus dirt FULL_CUBE
# "back walls" at the NE and NW bank-neighbor coords on the same lower layer.
# SE/SW directions are intentionally skipped — those walls would sit between
# the camera and the water surface and would obstruct the view.
#
# When a bank's altitude exceeds the water altitude (e.g. bank at T+2 next to
# water at T after smoothing allows a one-tier rise), a single dirt cube at
# `water_alt - 2` would float below the bank with a visual gap. The wall loop
# stacks dirt cubes from `bank_alt - 2` down to `water_alt - 2` so the column
# reads as a single tall back wall flush with the bank above.
#
# Reused for both regular WATER cells (water_alt = c.altitude, mask =
# c.shore_mask) and waterfall basins (water_alt = c.altitude - 2, mask
# computed via `_basin_shore_mask`).
func _paint_underwater_fill(water_pos: Vector2i, water_alt: int, shore_mask: int) -> void:
	var floor_alt: int = water_alt - 2
	var floor_layer: TileMapLayer = _layers.get(floor_alt, null)
	if floor_layer == null:
		return
	_set_dirt_cell(floor_layer, water_pos, TileSlots.FLAT)

	var wall_dirs: Array[Vector2i] = [DiamondCompass.DIR_NE, DiamondCompass.DIR_NW]
	for d in wall_dirs:
		var bit: int = DiamondCompass.face_bit_for_dir(d)
		if (shore_mask & bit) == 0:
			continue
		var bank_pos: Vector2i = water_pos + d
		var bank_cell: TerrainCell = _grid.at_or_null(bank_pos.x, bank_pos.y)
		if bank_cell == null:
			continue
		# From a fall's basin, not its lip: the tiles between are the fall itself.
		var bank_alt: int = bank_cell.water_level() if bank_cell.is_water() else bank_cell.altitude
		var top: int = bank_alt - 2
		var cur: int = top
		while cur >= floor_alt:
			var l: TileMapLayer = _layers.get(cur, null)
			if l != null:
				_set_dirt_cell(l, bank_pos, TileSlots.FULL_CUBE)
			cur -= 2


# Thin helper that resolves the dirt source's atlas coord for `kind` and sets
# the cell. Warns once per missing kind rather than crashing — the dirt source
# is expected to have FLAT and FULL_CUBE painted, but an editor accident
# shouldn't take down generation.
func _set_dirt_cell(layer: TileMapLayer, pos: Vector2i, kind: StringName) -> void:
	var idx: TileKindIndex = _indices[TileSlots.SOURCE_DIRT]
	if not idx.has(kind):
		push_warning(
			"TerrainPainter: tile_kind '%s' missing on dirt source — skipping underwater fill at %s."
			% [kind, pos]
		)
		return
	var coord: Vector2i = idx.coord(kind)
	layer.set_cell(pos, TileSlots.SOURCE_DIRT, coord, 0)


# ----------------------------------------------------------------------------
# Mappings
# ----------------------------------------------------------------------------

static func _source_for_biome(biome: int) -> int:
	match biome:
		TerrainCell.Biome.GRASS: return TileSlots.SOURCE_GRASS
		TerrainCell.Biome.DIRT: return TileSlots.SOURCE_DIRT
		TerrainCell.Biome.ROCK: return TileSlots.SOURCE_ROCK
		TerrainCell.Biome.SNOW: return TileSlots.SOURCE_SNOW
	return TileSlots.SOURCE_GRASS


static func _ground_shape_to_kind(shape: int) -> StringName:
	match shape:
		TerrainCell.GroundShape.FULL_CUBE: return TileSlots.FULL_CUBE
		TerrainCell.GroundShape.FLAT: return TileSlots.FLAT
		TerrainCell.GroundShape.SLOPE_NE: return TileSlots.SLOPE_NE
		TerrainCell.GroundShape.SLOPE_NW: return TileSlots.SLOPE_NW
		TerrainCell.GroundShape.SLOPE_SE: return TileSlots.SLOPE_SE
		TerrainCell.GroundShape.SLOPE_SW: return TileSlots.SLOPE_SW
	return TileSlots.FULL_CUBE


# Shore mask bit layout (from terrain_generator.gd):
#   bit 0 (1)   = NE face neighbor is land
#   bit 1 (2)   = NW face neighbor is land
#   bit 2 (4)   = SE face neighbor is land
#   bit 3 (8)   = SW face neighbor is land
#   bit 4 (16)  = N apex (diagonal) neighbor is land
#   bit 5 (32)  = E apex neighbor is land
#   bit 6 (64)  = S apex neighbor is land
#   bit 7 (128) = W apex neighbor is land
#
# Painted shore tiles:
#   EDGE_NE/NW/SE/SW    = single face shore
#   CORNER_N/E/S/W      = two adjacent face shores (convex water corner /
#                         concave land corner; water apex pokes into land)
#   INNER_N/E/S/W       = no face shores, but the named apex cell is land
#                         (concave water corner / convex land corner; a small
#                         notch of land pokes into the water from the apex)
static func _shore_kind_for_mask(mask: int) -> StringName:
	var face: int = mask & 0xF
	# Face shores dominate. When any face neighbor is land, the apex bits are
	# implied or ambiguous and we render the face/corner tile instead.
	match face:
		1: return TileSlots.EDGE_NE
		2: return TileSlots.EDGE_NW
		4: return TileSlots.EDGE_SE
		8: return TileSlots.EDGE_SW
		3: return TileSlots.CORNER_N
		5: return TileSlots.CORNER_E
		12: return TileSlots.CORNER_S
		10: return TileSlots.CORNER_W
		6: return TileSlots.EDGE_NW_SE # banks NW+SE, channel runs NE-SW axis
		9: return TileSlots.EDGE_NE_SW # banks NE+SW, channel runs NW-SE axis
	if face != 0:
		# Unsupported face combination (3-sided, fully enclosed). Fall back to
		# the lowest-bit single edge so something paints.
		if mask & 1: return TileSlots.EDGE_NE
		if mask & 2: return TileSlots.EDGE_NW
		if mask & 4: return TileSlots.EDGE_SE
		if mask & 8: return TileSlots.EDGE_SW
	# face == 0: open water on all four sides. Check apex bits for inner
	# (concave) corners. Multiple apex bits set is rare (would imply two
	# diagonal land cells but no face neighbors); fall through to flat water
	# in that case rather than picking arbitrarily.
	var apex: int = (mask >> 4) & 0xF
	match apex:
		1: return TileSlots.INNER_N
		2: return TileSlots.INNER_E
		4: return TileSlots.INNER_S
		8: return TileSlots.INNER_W
	return TileSlots.WATER_FLAT


# `rise_dir` is the direction of the cliff above the waterfall (i.e. -flow).
# The TOP/BOTTOM/BOTH/NONE suffix encodes position within a vertically
# stacked waterfall column: BOTH = single-tile drop (lip + splash), TOP =
# topmost of a multi-tile drop (lip only), BOTTOM = bottommost (splash only),
# NONE = middle tile (continuous water, no rock framing).
#
# Drop height is stored on the WATERFALL cell as `drop_height` (half-steps).
# `_paint_waterfall_column` walks layers between the lip and the bottom and
# resolves each layer's tile kind via this helper.
static func _fall_kind_for_rise_and_position(rise_dir: Vector2i, position: StringName) -> StringName:
	if rise_dir == DiamondCompass.DIR_NE:
		match position:
			&"BOTH": return TileSlots.FALL_NE_BOTH
			&"TOP": return TileSlots.FALL_NE_TOP
			&"BOTTOM": return TileSlots.FALL_NE_BOTTOM
			&"NONE": return TileSlots.FALL_NE_NONE
	elif rise_dir == DiamondCompass.DIR_NW:
		match position:
			&"BOTH": return TileSlots.FALL_NW_BOTH
			&"TOP": return TileSlots.FALL_NW_TOP
			&"BOTTOM": return TileSlots.FALL_NW_BOTTOM
			&"NONE": return TileSlots.FALL_NW_NONE
	# SE/SW rises are unpainted in the current water atlas — caller falls back.
	return &""


static func _water_alt_for_flow(flow: Vector2i) -> int:
	if flow == DiamondCompass.DIR_NE:
		return _WATER_ALT_NE
	if flow == DiamondCompass.DIR_NW:
		return _WATER_ALT_NW
	if flow == DiamondCompass.DIR_SE:
		return _WATER_ALT_SE
	if flow == DiamondCompass.DIR_SW:
		return _WATER_ALT_SW
	return _WATER_ALT_STILL
