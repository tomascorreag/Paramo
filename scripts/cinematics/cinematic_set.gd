class_name CinematicSet
extends Resource

## A dressed mountain for socials/demo renders: the procedural generator at a
## scouted seed, with the scatter rewritten where the camera looks.
##
## Terrain stays procedural (pick the seed with the director's --scout render);
## objects are dressed on `ProceduralWorld.objects_planned`, after the scatter
## decided what grows where and before anything is spawned, so a placed plant is
## a normal spawned occupant (registered, swaying, inspectable).
##
## Order: `clear_rects` empty their cells, then `placements` are written, then
## `mature_rects` force the last growth stage. Cells are grid cells (the scout
## render labels them).

@export var generation_params: TerrainGenerationParams = preload(
		"res://resources/terrain/procedural_test_1.tres")
@export var seed: int = 26
## EcosystemProfile id (`chingaza` / `guerrero` / `nevados`).
@export var ecosystem: StringName = &"chingaza"

@export_group("Terrain")
## cell -> altitude (even half-steps): the cell becomes flat ground at that
## altitude, whatever the generator made of it (water included). For joining
## a path the generator left only diagonally connected. Applied after
## generation and before painting; lake/river shore edges are recomputed, and
## the cell takes its biome from a non-ROCK ground neighbour at the same
## altitude (else DIRT): ROCK is painted as unwalkable scree.
@export var ground_cells: Dictionary[Vector2i, int] = {}

@export_group("Dressing")
## Every object in these rects is removed. Rects are inclusive of position,
## exclusive of end (Rect2i semantics).
@export var clear_rects: Array[Rect2i] = []
## Whether clear_rects also remove rocks, or only plants.
@export var clear_rocks: bool = false
## cell -> object kind (`frailejon`, `chusquea`, `rock_moss`, ...; see
## ObjectPainter._DATA_BY_KIND). Plants are spawned at their last growth stage.
@export var placements: Dictionary[Vector2i, StringName] = {}
## Every plant in these rects is spawned at its last growth stage, so the
## framed area reads as an established stand rather than a nursery.
@export var mature_rects: Array[Rect2i] = []


## Rewrites generated cells. Connected to ProceduralWorld.grid_generated.
func apply_terrain(grid: TerrainGrid) -> void:
	if ground_cells.is_empty():
		return
	for cell: Vector2i in ground_cells:
		var c: TerrainCell = grid.at_or_null(cell.x, cell.y)
		if c == null:
			push_warning("CinematicSet: ground cell %s is off the grid." % cell)
			continue
		c.kind = TerrainCell.Kind.GROUND
		c.altitude = ground_cells[cell]
		c.ground_shape = TerrainCell.GroundShape.FULL_CUBE
		c.water_flow = Vector2i.ZERO
		c.river_width = 0
		c.shore_mask = 0
		c.object_kind = &""
		# ROCK paints the scree tiles, which are not walkable; a forced cell is
		# there to be walked on (or to stand a ladder on), so it never takes it.
		c.biome = TerrainCell.Biome.DIRT
		for d: Vector2i in DiamondCompass.FACE_DIRS:
			var n: TerrainCell = grid.at_or_null(cell.x + d.x, cell.y + d.y)
			if n != null and n.kind == TerrainCell.Kind.GROUND and n.altitude == c.altitude \
					and n.biome != TerrainCell.Biome.ROCK and not ground_cells.has(cell + d):
				c.biome = n.biome
				c.biome_score = n.biome_score
				break
	# The water around a new ground cell now has land on that side.
	TerrainGenerator._assign_shore_masks(grid)


## Rewrites the planned scatter. Connected to ProceduralWorld.objects_planned.
func apply(grid: TerrainGrid, spawn_ctx: Dictionary) -> void:
	var mature: Dictionary = spawn_ctx.get_or_add("mature", {})
	for r: Rect2i in clear_rects:
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				var c: TerrainCell = grid.at_or_null(x, y)
				if c == null or c.object_kind == &"":
					continue
				if not clear_rocks and not (ObjectPainter.data_for(c.object_kind) is PlantObjectData):
					continue
				c.object_kind = &""
				mature.erase(Vector2i(x, y))
	for cell: Vector2i in placements:
		var c: TerrainCell = grid.at_or_null(cell.x, cell.y)
		var kind: StringName = placements[cell]
		if c == null or c.kind != TerrainCell.Kind.GROUND:
			push_warning("CinematicSet: placement %s is not ground; skipped." % cell)
			continue
		if ObjectPainter.data_for(kind) == null:
			push_warning("CinematicSet: unknown object kind '%s' at %s." % [kind, cell])
			continue
		# Nothing grows on snow in the game (every species' SNOW density is 0),
		# so a set may not plant there either.
		if c.biome == TerrainCell.Biome.SNOW and ObjectPainter.data_for(kind) is PlantObjectData:
			push_warning("CinematicSet: placement %s (%s) is on snow; skipped." % [cell, kind])
			continue
		c.object_kind = kind
		mature[cell] = true
	for r: Rect2i in mature_rects:
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				var c: TerrainCell = grid.at_or_null(x, y)
				if c != null and ObjectPainter.data_for(c.object_kind) is PlantObjectData:
					mature[Vector2i(x, y)] = true
