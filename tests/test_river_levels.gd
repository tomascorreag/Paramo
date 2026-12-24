extends GutTest

# TerrainGenerator._settle_river on hand-made rivers: the shapes two walkers leave
# when they disagree about the water level. verify_terrain_invariants.gd checks the
# same rule over whole generated maps.

const NE := TerrainCell.DIR_NE
const NW := TerrainCell.DIR_NW


# A 4x4 grid holding only the given water cells, settled.
func _settled(levels: Dictionary[Vector2i, int]) -> TerrainGrid:
	var grid := TerrainGrid.new(4, 4)
	for at: Vector2i in levels:
		var c := grid.at(at.x, at.y)
		c.kind = TerrainCell.Kind.WATER
		c.altitude = levels[at]
	TerrainGenerator._settle_river(grid)
	return grid


func test_a_step_between_two_streams_becomes_a_fall() -> void:
	var low := _settled({Vector2i(1, 1): 8, Vector2i(1, 2): 4}).at(1, 2)
	assert_eq(low.kind, TerrainCell.Kind.WATERFALL)
	assert_eq(low.fall_rise_dir, NE)
	assert_eq(low.altitude, 8, "stored at its lip")
	assert_eq(low.water_level(), 4)
	assert_eq(low.fall_rise_dir_b, Vector2i.ZERO)


func test_water_from_both_sides_falls_down_both_faces() -> void:
	var low := _settled({Vector2i(1, 2): 8, Vector2i(2, 1): 6, Vector2i(2, 2): 2}).at(2, 2)
	assert_eq(low.fall_rise_dir, NW, "the taller face is the primary one")
	assert_eq(low.drop_height, 6)
	assert_eq(low.fall_rise_dir_b, NE)
	assert_eq(low.drop_height_b, 4)


func test_a_pool_behind_higher_water_rises_to_meet_it() -> void:
	var grid := _settled({Vector2i(1, 0): 10, Vector2i(1, 1): 4, Vector2i(1, 2): 6})
	assert_eq(grid.at(1, 1).water_level(), 6)
	assert_eq(grid.at(1, 1).altitude, 10, "still falls from the water above it")
	assert_eq(grid.at(1, 2).kind, TerrainCell.Kind.WATER)
	assert_eq(grid.at(1, 2).altitude, 6)
