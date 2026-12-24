class_name PlacementSite
extends RefCounted

## Where a two-click placement starts, and what it has to work around: everything
## a TraversalBlueprint needs to judge a far end. Made by
## TraversalPlacementController on the first click.

var pathfinder: Pathfinder
## The first click's cell.
var origin: Vector2i
## May not be built across. Null (tools, tests) means nobody is in the way.
var player: Player
## Cells held by something building does not clear (TileGrid.held_cells).
var blocked: Dictionary = {}


func _init(pf: Pathfinder, at: Vector2i, who: Player = null) -> void:
	pathfinder = pf
	origin = at
	player = who
	refresh()


## Look again at what holds which cell.
func refresh() -> void:
	blocked = grid().held_cells() if grid() != null else {}


## Read each time: a build can replace the grid while a placement is open.
func grid() -> TileGrid:
	return pathfinder.grid() if pathfinder != null else null


func player_cell() -> Vector2i:
	return player.current_cell if player != null else Pathfinder.NO_CELL


## Altitude of the flat at `cell`, 0 where there is no tile.
func altitude_of(cell: Vector2i) -> int:
	var tile := grid().get_tile(cell) if grid() != null else null
	return tile.altitude_low if tile != null else 0
