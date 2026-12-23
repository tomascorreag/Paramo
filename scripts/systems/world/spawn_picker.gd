class_name SpawnPicker
extends RefCounted

# ============================================================================
# SpawnPicker
# ============================================================================
#
# Where the player starts, read off the abstract TerrainGrid. Pure and static:
# no scene, no rng, so ProceduralWorld (in the editor too), SimWorld and the
# tests all get the same cell for the same map.
#
# It reads the cells' object flags, so WHEN it runs matters:
# ObjectPainter.begin_populate calls it between the scatter and the guaranteed
# frailejón.
#
# ============================================================================

# Smallest same-altitude grass plateau, in cells, worth starting on.
const MIN_PLATEAU_SIZE: int = 8


## Where the player starts, or (-1, -1) when the map has no level ground.
## Preferred: the interior of the largest contiguous same-altitude grass
## plateau (FLAT/FULL_CUBE GROUND, biome == GRASS, no blocking object). Falls
## back to the legacy "any flat ground" pick when no plateau meets
## MIN_PLATEAU_SIZE — keeps degenerate seeds (rocky / dry) playable.
static func player_cell(grid: TerrainGrid) -> Vector2i:
	var plateau: Dictionary = _find_largest_grass_plateau(grid)
	if not plateau.is_empty():
		return _pick_interior_cell(grid, plateau["cells"], plateau["altitude"])
	return _any_flat_cell(grid)


# Legacy scoring loop kept verbatim as a safety net: lowest-altitude
# FLAT/FULL_CUBE GROUND with a walkable face neighbor (or, failing that, an
# isolated flat cell with a warning). Slopes are excluded because the player
# anchor looks odd half-way up a tapered tile.
static func _any_flat_cell(grid: TerrainGrid) -> Vector2i:
	var center := Vector2(grid.width * 0.5, grid.height * 0.5)
	var best := Vector2i(-1, -1)
	var best_alt: int = 0x7FFFFFFF
	var best_dist_sq: float = INF
	var fallback := Vector2i(-1, -1)
	var fallback_alt: int = 0x7FFFFFFF
	var fallback_dist_sq: float = INF
	for y in grid.height:
		for x in grid.width:
			var c: TerrainCell = grid.at(x, y)
			if not c.is_level_ground():
				continue
			if c.object_kind != &"":
				continue
			var cell := Vector2i(x, y)
			var d := Vector2(x, y) - center
			var dist_sq: float = d.x * d.x + d.y * d.y
			if c.altitude < fallback_alt \
					or (c.altitude == fallback_alt and dist_sq < fallback_dist_sq):
				fallback = cell
				fallback_alt = c.altitude
				fallback_dist_sq = dist_sq
			if not _has_walkable_neighbor(grid, cell, c.altitude):
				continue
			if c.altitude < best_alt \
					or (c.altitude == best_alt and dist_sq < best_dist_sq):
				best = cell
				best_alt = c.altitude
				best_dist_sq = dist_sq
	if best.x < 0 and fallback.x >= 0:
		push_warning(
			"SpawnPicker: no walkable cell with a walkable neighbor; "
			+ "falling back to isolated cell %s (player may be stuck)." % fallback
		)
		return fallback
	return best


# 4-connected BFS over face neighbors. A "plateau cell" is GROUND + FLAT/FULL_CUBE
# + GRASS + no object; an edge between two cells requires equal altitude (so a
# component never spans tiers). Returns the largest qualifying component as
# `{cells: PackedInt32Array, altitude: int}` (cells encoded `y*width + x`), or
# `{}` if no component reaches MIN_PLATEAU_SIZE. Tiebreaks larger components
# first, then lower altitude, then closer to map center.
static func _find_largest_grass_plateau(grid: TerrainGrid) -> Dictionary:
	var w: int = grid.width
	var h: int = grid.height
	var visited := PackedByteArray()
	visited.resize(w * h)
	var center := Vector2(w * 0.5, h * 0.5)
	var best_cells := PackedInt32Array()
	var best_size: int = 0
	var best_alt: int = 0x7FFFFFFF
	var best_dist_sq: float = INF
	var frontier := PackedInt32Array()
	for y in h:
		for x in w:
			var idx: int = y * w + x
			if visited[idx] != 0:
				continue
			var seed_cell: TerrainCell = grid.at(x, y)
			if not _is_plateau_cell(seed_cell):
				continue
			var alt: int = seed_cell.altitude
			# Flood fill this component, gated on equal-altitude edges.
			frontier.clear()
			frontier.append(idx)
			visited[idx] = 1
			var component := PackedInt32Array()
			component.append(idx)
			var sum_x: int = x
			var sum_y: int = y
			var head: int = 0
			while head < frontier.size():
				var cur: int = frontier[head]
				head += 1
				var cx: int = cur % w
				var cy: int = cur / w
				for d in DiamondCompass.FACE_DIRS:
					var nx: int = cx + d.x
					var ny: int = cy + d.y
					if nx < 0 or ny < 0 or nx >= w or ny >= h:
						continue
					var nidx: int = ny * w + nx
					if visited[nidx] != 0:
						continue
					var nc: TerrainCell = grid.at(nx, ny)
					if nc.altitude != alt:
						continue
					if not _is_plateau_cell(nc):
						continue
					visited[nidx] = 1
					frontier.append(nidx)
					component.append(nidx)
					sum_x += nx
					sum_y += ny
			var size: int = component.size()
			if size < MIN_PLATEAU_SIZE:
				continue
			var centroid := Vector2(float(sum_x) / size, float(sum_y) / size)
			var dv := centroid - center
			var dist_sq: float = dv.x * dv.x + dv.y * dv.y
			var take: bool = false
			if size > best_size:
				take = true
			elif size == best_size:
				if alt < best_alt:
					take = true
				elif alt == best_alt and dist_sq < best_dist_sq:
					take = true
			if take:
				best_cells = component
				best_size = size
				best_alt = alt
				best_dist_sq = dist_sq
	if best_size == 0:
		return {}
	return {"cells": best_cells, "altitude": best_alt}


# Inside the chosen component, prefer a fully-interior cell (4 in-component
# face neighbors). Tiebreak by smaller squared distance to the component
# centroid, so the player lands near the middle of the patch rather than its
# edge.
static func _pick_interior_cell(grid: TerrainGrid, cells: PackedInt32Array, altitude: int) -> Vector2i:
	var w: int = grid.width
	var member := {}
	var sum_x: int = 0
	var sum_y: int = 0
	for idx in cells:
		member[idx] = true
		sum_x += idx % w
		sum_y += idx / w
	var n: int = cells.size()
	var centroid := Vector2(float(sum_x) / n, float(sum_y) / n)
	var best := Vector2i(-1, -1)
	var best_neighbors: int = -1
	var best_dist_sq: float = INF
	for idx in cells:
		var x: int = idx % w
		var y: int = idx / w
		var neighbors: int = 0
		for d in DiamondCompass.FACE_DIRS:
			var nidx: int = (y + d.y) * w + (x + d.x)
			if member.has(nidx):
				neighbors += 1
		var dv := Vector2(x, y) - centroid
		var dist_sq: float = dv.x * dv.x + dv.y * dv.y
		var take: bool = false
		if neighbors > best_neighbors:
			take = true
		elif neighbors == best_neighbors and dist_sq < best_dist_sq:
			take = true
		if take:
			best = Vector2i(x, y)
			best_neighbors = neighbors
			best_dist_sq = dist_sq
	return best


static func _is_plateau_cell(c: TerrainCell) -> bool:
	return c.is_level_ground() and c.biome == TerrainCell.Biome.GRASS and c.object_kind == &""


# A face neighbor is "walkable" if it's GROUND at the same altitude and
# either flat or full-cube (so the player can step laterally), or if it's
# a slope connecting this cell to its high end (alt+2). This is a coarse
# proxy for the Pathfinder's walkability rules — sufficient to reject
# truly isolated 1x1 islands, but doesn't substitute for a runtime path
# check from the player anchor.
static func _has_walkable_neighbor(grid: TerrainGrid, cell: Vector2i, alt: int) -> bool:
	for d in DiamondCompass.FACE_DIRS:
		var n: Vector2i = cell + d
		var nc: TerrainCell = grid.at_or_null(n.x, n.y)
		if nc == null or nc.kind != TerrainCell.Kind.GROUND:
			continue
		# Same-altitude flat / full cube → walk laterally.
		if nc.altitude == alt and nc.is_level_ground():
			return true
		# Slope on the same tier rising AWAY from us (so the slope's low
		# end touches us) is walkable up. Slope altitude = LOW end.
		if nc.altitude == alt and _slope_rises_in(nc.ground_shape, d):
			return true
		# Slope at one tier below rising TOWARD us (so its high end sits at
		# our altitude) is walkable down.
		if nc.altitude == alt - 2 and _slope_rises_in(nc.ground_shape, -d):
			return true
	return false


# True iff the slope's rise direction matches `dir`. Returns false for
# non-slope shapes.
static func _slope_rises_in(shape: int, dir: Vector2i) -> bool:
	match shape:
		TerrainCell.GroundShape.SLOPE_NE: return dir == TerrainCell.DIR_NE
		TerrainCell.GroundShape.SLOPE_NW: return dir == TerrainCell.DIR_NW
		TerrainCell.GroundShape.SLOPE_SE: return dir == TerrainCell.DIR_SE
		TerrainCell.GroundShape.SLOPE_SW: return dir == TerrainCell.DIR_SW
	return false


## Centroid cell of the summit lake, which is the WATER that does not flow. Returns
## (-1, -1) when the map has no lake, so the opening camera pan falls back to its
## default start pose. The river/waterfalls are excluded so the centroid sits in the
## lake body, not dragged south.
static func lake_center(grid: TerrainGrid) -> Vector2i:
	var sx: int = 0
	var sy: int = 0
	var n: int = 0
	for y in grid.height:
		for x in grid.width:
			var c: TerrainCell = grid.at(x, y)
			if c.kind == TerrainCell.Kind.WATER and c.water_flow == Vector2i.ZERO:
				sx += x
				sy += y
				n += 1
	if n == 0:
		return Vector2i(-1, -1)
	return Vector2i(sx / n, sy / n)
