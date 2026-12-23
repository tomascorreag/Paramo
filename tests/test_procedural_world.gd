extends GutTest

# ProceduralWorld's own logic: the picks it makes on the abstract grid, one generation at a
# time, and the layer altitudes its scenes author. Terrain itself is checked by
# verify_terrain_invariants.gd.

const TILE_SET := "res://resources/tiles/base_tileset.tres"


func _ground(grid: TerrainGrid, at: Vector2i, altitude: int,
		shape: int = TerrainCell.GroundShape.FULL_CUBE) -> void:
	var c := grid.at(at.x, at.y)
	c.kind = TerrainCell.Kind.GROUND
	c.altitude = altitude
	c.ground_shape = shape


func _water(grid: TerrainGrid, at: Vector2i, flow: Vector2i) -> void:
	var c := grid.at(at.x, at.y)
	c.kind = TerrainCell.Kind.WATER
	c.water_flow = flow


# --- Grid picks --------------------------------------------------------------

func test_the_lake_centre_ignores_the_river() -> void:
	var grid := TerrainGrid.new(20, 20)
	for y in range(2, 5):
		for x in range(2, 5):
			_water(grid, Vector2i(x, y), Vector2i.ZERO)
	for y in range(5, 20):
		_water(grid, Vector2i(3, y), TerrainCell.DIR_SW)
	assert_eq(SpawnPicker.lake_center(grid), Vector2i(3, 3))


func test_a_map_without_a_lake_has_no_lake_centre() -> void:
	var grid := TerrainGrid.new(6, 6)
	_water(grid, Vector2i(3, 3), TerrainCell.DIR_SW)
	assert_eq(SpawnPicker.lake_center(grid), Vector2i(-1, -1))


# A lone flat cell beside one slope. Slopes store their LOW end, so a slope on our tier is
# a way up only if it rises away from us, and one a tier below a way down only if it rises
# toward us. The other two touch us with a wall.
func test_a_slope_is_a_way_out_only_from_the_end_that_meets_the_cell() -> void:
	var here := Vector2i(2, 2)
	var toward := TerrainCell.DIR_NE
	for case: Array in [
		[4, TerrainCell.GroundShape.SLOPE_NE, true, "up a slope rising away"],
		[4, TerrainCell.GroundShape.SLOPE_SW, false, "the high end of a slope on our tier"],
		[2, TerrainCell.GroundShape.SLOPE_SW, true, "down a slope rising toward us"],
		[2, TerrainCell.GroundShape.SLOPE_NE, false, "the low end of a slope a tier below"],
	]:
		var grid := TerrainGrid.new(5, 5)
		_ground(grid, here, 4)
		_ground(grid, here + toward, case[0], case[1])
		assert_eq(SpawnPicker._has_walkable_neighbor(grid, here, 4), case[2], case[3])


# --- One generation at a time ------------------------------------------------

func _small_world() -> ProceduralWorld:
	var pw := ProceduralWorld.new()
	pw.auto_generate_on_ready = false
	pw.show_loading_overlay = false
	pw.use_threaded_generation = false
	pw.generation_params = TerrainGenerationParams.new()
	pw.generation_params.width = 40
	pw.generation_params.height = 40
	for altitude in range(-8, 34, 2):
		var layer := TileMapLayer.new()
		layer.tile_set = load(TILE_SET)
		layer.set_meta(&"altitude", altitude)
		pw.add_child(layer)
		if altitude < 0:
			pw.cliff_layers.append(layer)
		else:
			pw.ground_layers.append(layer)
	add_child_autofree(pw)
	watch_signals(pw)
	return pw


func _painted(pw: ProceduralWorld) -> Array:
	return pw.ground_layers.map(func(l: TileMapLayer) -> PackedByteArray: return l.tile_map_data)


func test_a_second_generation_cannot_start_on_top_of_the_first() -> void:
	var pw := _small_world()
	pw.seed_override = 1
	pw.regenerate()
	var expected := _painted(pw)
	assert_signal_emit_count(pw, "generation_finished", 1)

	pw.regenerate_async()
	assert_signal_emit_count(pw, "generation_finished", 1, "control: this one takes frames")
	pw.seed_override = 2
	pw.regenerate()
	pw.regenerate_async()
	await wait_frames(60)
	assert_signal_emit_count(pw, "grid_generated", 2, "both late calls are refused")
	assert_signal_emit_count(pw, "generation_finished", 2)
	assert_eq(_painted(pw), expected, "and the map is all seed 1's")


func test_generation_can_run_again_once_it_has_finished_or_failed() -> void:
	var pw := _small_world()
	pw.seed_override = 1
	# From the signal itself: whoever waits for a map may ask for the next one.
	pw.generation_finished.connect(func() -> void:
		pw.seed_override = 2
		pw.regenerate(), CONNECT_ONE_SHOT)
	pw.regenerate()
	assert_signal_emit_count(pw, "generation_finished", 2)

	var layers := pw.ground_layers
	pw.ground_layers = []
	pw.regenerate()
	assert_signal_emit_count(pw, "generation_finished", 2, "control: no layers, no map")
	pw.ground_layers = layers
	pw.regenerate()
	assert_signal_emit_count(pw, "generation_finished", 3)


# --- Authored layers ---------------------------------------------------------

# LayerConfigurator's Apply button writes `altitudes` onto the layers, so any entry that
# disagrees with what the layer already carries is a click away from flattening the map.
func test_apply_would_change_no_layer_in_any_map() -> void:
	for path: String in [
		"res://scenes/templates/gameplay_base.tscn",
		"res://scenes/templates/procedural_base.tscn",
		"res://scenes/maps/level1.tscn",
		"res://scenes/maps/procedural_test.tscn",
		"res://scenes/cinematics/cinematic.tscn",
	]:
		var map: Node = (load(path) as PackedScene).instantiate()
		var conf := map.get_node(^"LayerConfigurator") as GroundLayerConfigurator
		var authored: Array = conf.layers.map(
			func(l: TileMapLayer) -> int: return int(l.get_meta(&"altitude")))
		assert_eq(Array(conf.altitudes), authored, path)
		map.free()
