extends RefCounted

# Hand-placed grids and the few things that stand on them. Everything here is the REAL
# TileGrid / Pathfinder / CellData, so a rule those classes gain is one the tests get too.
#
#   const Grids := preload("res://tests/fixtures/grids.gd")


## Flat walkable ground at `altitude` half-steps.
static func put_flat(grid: TileGrid, cell: Vector2i, altitude: int = 0,
		layer: TileMapLayer = null, kind: StringName = &"FLAT") -> CellData:
	var data := CellData.make_walkable(layer, kind, Vector2i.ZERO, altitude, altitude)
	grid._test_put(cell, data)
	return data


## Flat ground over a `size` rectangle from `origin`.
static func put_rect(grid: TileGrid, origin: Vector2i, size: Vector2i, altitude: int = 0) -> void:
	for x in range(origin.x, origin.x + size.x):
		for y in range(origin.y, origin.y + size.y):
			put_flat(grid, Vector2i(x, y), altitude)


## A ramp climbing from `low` to `high` toward `rise`.
static func put_ramp(grid: TileGrid, cell: Vector2i, low: int, high: int,
		rise: Vector2i = Vector2i(0, -1), kind: StringName = &"HALF_STAIR_NE") -> void:
	grid._test_put(cell, CellData.make_walkable(null, kind, rise, low, high))


## A Pathfinder over `grid`, or over a fresh empty one. Skips rebuild(), which needs
## painted layers. The caller frees it.
static func pathfinder(grid: TileGrid = null) -> Pathfinder:
	var pf := Pathfinder.new()
	pf._grid = grid if grid != null else TileGrid.new()
	return pf


## A live burn on `layer`, half its fuel gone, as FireManager._ignite would have left it
## without the VFX node.
static func burn(layer: TileMapLayer, grass_coord: Vector2i = Vector2i.ZERO,
		fuel: float = 0.5, fuel_max: float = 1.0) -> BurnState:
	var state := BurnState.new()
	state.age = 1.0
	state.fuel = fuel
	state.fuel_max = fuel_max
	state.grass_coord = grass_coord
	state.grass_layer = layer
	return state


## Blocks the cell it is set on.
class Blocker extends WorldOccupant:
	func blocks_movement() -> bool:
		return true
