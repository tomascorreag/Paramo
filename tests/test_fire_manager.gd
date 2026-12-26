extends GutTest

const Grids := preload("res://tests/fixtures/grids.gd")

# Guards the world-lifetime rules of FireManager — which events are allowed to
# put fires out. The regression these exist for: Pathfinder.rebuild() runs on
# every structure placement (bridge, ladder, rock removal), so treating its
# graph_changed as "a new world arrived" extinguished every fire on the map the
# instant the player built anything.
#
# White-box: FireManager is an autoload that needs a Pathfinder, a TileGrid and
# a painted map to run for real. These inject the minimum stubs and call the
# handlers directly, as the signals would.

const MANAGER_SCRIPT: String = "res://scripts/systems/ecology/fire_manager.gd"


var _manager: Node = null
var _layer: TileMapLayer = null
var _grid: TileGrid = null


func before_each() -> void:
	_manager = load(MANAGER_SCRIPT).new()
	add_child_autofree(_manager)
	_layer = TileMapLayer.new()
	add_child_autofree(_layer)
	_grid = TileGrid.new()


# A burning entry as _ignite writes it, minus the VFX node (whose _ready needs a
# real tileset). Null is a legal value: the headless sim has none either.
func _add_burning(cell: Vector2i) -> void:
	Grids.put_flat(_grid, cell, 0, _layer)
	_manager._grid = _grid
	_manager._burning[cell] = Grids.burn(_layer)


func test_grid_cell_count_reads_the_attached_grid() -> void:
	# The whole-mountain denominator RegrowthManager's appeal divides by.
	assert_eq(_manager.grid_cell_count(), 0, "no world attached -> 0")
	_add_burning(Vector2i(1, 1))
	_add_burning(Vector2i(2, 1))
	assert_eq(_manager.grid_cell_count(), 2)


func test_graph_changed_does_not_put_fires_out() -> void:
	# The build path: place a structure -> Pathfinder.rebuild() -> graph_changed.
	var cell := Vector2i(4, 7)
	_add_burning(cell)

	var pf := Grids.pathfinder(_grid)
	add_child_autofree(pf)
	_manager._pathfinder = pf

	_manager._on_graph_changed()
	# The handler defers its grid refresh (Pathfinder emits from inside
	# rebuild()), so let the idle callback land before asserting.
	await get_tree().process_frame
	await get_tree().process_frame

	assert_true(_manager.is_burning(cell),
		"a graph rebuild is not a new world — the fire must keep burning")


func test_graph_changed_drops_cells_the_new_grid_no_longer_has() -> void:
	# The legitimate half of the old wipe: a rebuild whose grid no longer
	# describes the cell (e.g. bounds_clip shrank the playable area).
	var cell := Vector2i(4, 7)
	_add_burning(cell)
	_grid._test_put(cell, null)

	_manager._prune_stale_burns()

	assert_false(_manager.is_burning(cell),
		"a cell the rebuilt grid has no tile for must be dropped")


func test_prune_drops_cells_whose_layer_left_the_tree() -> void:
	var cell := Vector2i(4, 7)
	_add_burning(cell)
	_layer.get_parent().remove_child(_layer)

	_manager._prune_stale_burns()

	assert_false(_manager.is_burning(cell),
		"a fire whose TileMapLayer is gone can no longer be repainted — drop it")


func test_attaching_to_a_different_pathfinder_wipes() -> void:
	# Scene reload: the autoload survives, the world doesn't.
	var cell := Vector2i(4, 7)
	_add_burning(cell)
	var first := Grids.pathfinder()
	add_child_autofree(first)
	_manager._pathfinder = first

	var second := Grids.pathfinder(_grid)
	add_child_autofree(second)
	_manager._attach_to_pathfinder(second)

	assert_false(_manager.is_burning(cell),
		"a different Pathfinder means a different world — fires go with it")


func test_wipe_clears_every_fire() -> void:
	_add_burning(Vector2i(1, 1))
	_add_burning(Vector2i(2, 2))

	_manager._wipe_all_fires()

	assert_eq(_manager._burning.size(), 0, "a wipe must leave no burning cells")


func test_fire_freezes_while_the_clock_is_paused() -> void:
	# The planning-phase bug: weather gated on TimeManager.paused but fire
	# did not, so fires burned in real time while the player sat in a paused
	# screen with no way to fight them. sim_tick must be a no-op when paused.
	var saved_paused: bool = TimeManager.paused
	var cell := Vector2i(3, 3)
	_add_burning(cell)
	var age_before: float = _manager._burning[cell].age

	TimeManager.paused = true
	_manager._time_manager = TimeManager
	_manager.sim_tick(1.0, 0.0)
	assert_eq(_manager._burning[cell].age, age_before,
			"a paused clock must freeze burn progression")

	TimeManager.paused = false
	_manager.sim_tick(1.0, 0.0)
	assert_gt(_manager._burning[cell].age, age_before,
			"unpausing resumes the burn")
	TimeManager.paused = saved_paused


func test_a_fire_outlives_the_plant_that_was_burning() -> void:
	# Removed, trampled or built over mid-fire: the cell still has to burn on, go
	# out and burn through.
	var cells: Array[Vector2i] = [Vector2i(3, 3), Vector2i(4, 3)]
	for cell in cells:
		_add_burning(cell)
		_manager._burning[cell].grass_coord = Vector2i(-1, -1)
		var plant := WorldOccupant.new()
		_manager._burning[cell].plant = plant
		plant.free()
	var saved_paused: bool = TimeManager.paused
	TimeManager.paused = false
	_manager._time_manager = TimeManager
	_manager.sim_tick(0.01, 0.0)
	TimeManager.paused = saved_paused
	assert_gt(_manager._burning[cells[1]].age, 1.0, "every fire ticked")
	_manager._extinguish(cells[0])
	_manager._complete_burn(cells[1])
	assert_false(_manager.is_burning(cells[0]), "doused")
	assert_false(_manager.is_burning(cells[1]), "burnt through")


func test_seeded_rng_makes_rain_extinguish_deterministic() -> void:
	# The balance simulator's contract: fire draws only from its own injected
	# rng, so a seeded manager replays identically. Drive the rain-extinguish
	# roll (the one stochastic path runnable on stubs — ignition/spread need a
	# painted tileset) over two identically-seeded managers and require the
	# same survivor set.
	var survivors: Array = []
	for pass_i in 2:
		var mgr: Node = load(MANAGER_SCRIPT).new()
		add_child_autofree(mgr)
		mgr.rng.seed = 424242
		var grid := TileGrid.new()
		for i in 12:
			var cell := Vector2i(i, 0)
			Grids.put_flat(grid, cell, 0, _layer)
			mgr._grid = grid
			mgr._burning[cell] = Grids.burn(_layer, Vector2i.ZERO, 5.0, 5.0)

		# Heavy rain, several steps: extinguish_p > 0 every step.
		for _step in 8:
			mgr._advance_burns(0.2, 1.0)
		var keys: Array = mgr._burning.keys()
		keys.sort()
		survivors.append(keys)

	assert_true(survivors[1].size() < 12,
			"heavy rain over 8 steps should extinguish something (p ~ 0.72 total)")
	assert_eq(survivors[0], survivors[1],
			"same seed must reproduce the same extinguish outcomes")


# The FTUE's scripted fire must still be one fire when the player reaches it.
func test_a_contained_fire_never_spreads() -> void:
	_layer.tile_set = load("res://resources/tiles/base_tileset.tres")
	var grass := (_layer.tile_set.get_source(0) as TileSetAtlasSource).get_tile_id(0)
	_manager.spawn_vfx = false
	_manager._grid = _grid
	var here := Vector2i(3, 3)
	for contained: bool in [true, false]:
		_manager._burning.clear()
		for cell in [here, here + Vector2i(1, 0), here + Vector2i(0, 1)]:
			Grids.put_flat(_grid, cell, 0, _layer)
			_layer.set_cell(cell, 0, grass)
		var fire := Grids.burn(_layer, grass, 1000.0, 1000.0)
		fire.contained = contained
		fire.age = 1000.0
		_manager._burning[here] = fire
		for _step in 400:
			_manager._advance_burns(0.25, 0.0, 0.25)
		if contained:
			assert_eq(_manager._burning.size(), 1, "a contained fire lit its neighbour")
		else:
			assert_gt(_manager.stats_spread_ignitions, 0, "the same fire uncontained must spread")


# The run opens in the rain, which used to put it out before the player got there.
func test_rain_leaves_a_contained_fire_burning_but_a_bucket_does_not() -> void:
	var scripted := Vector2i(3, 3)
	var natural := Vector2i(5, 3)
	for cell: Vector2i in [scripted, natural]:
		Grids.put_flat(_grid, cell, 0, _layer)
		_manager._burning[cell] = Grids.burn(_layer, Vector2i.ZERO, 1000.0, 1000.0)
	_manager._grid = _grid
	_manager._burning[scripted].contained = true
	for _step in 200:
		_manager._advance_burns(0.2, 1.0)
	assert_false(_manager.is_burning(natural), "heavy rain puts a natural fire out")
	assert_true(_manager.is_burning(scripted), "and leaves the lesson for the player")
	_manager.extinguish(scripted)
	assert_false(_manager.is_burning(scripted))


# --- The rules over painted ground ----------------------------------------------

func test_the_scripted_fire_glows_from_the_first_frame() -> void:
	_manager.spawn_vfx = false
	_manager._grid = _grid
	for cell: Vector2i in [Vector2i(3, 3), Vector2i(5, 3)]:
		_put_grass(cell)
		assert_true(_manager.ignite(cell, cell.x == 3, 30.0))
	var heat := func(cell: Vector2i) -> float:
		var b: BurnState = _manager._burning[cell]
		return FireDynamics.intensity(_manager.profile, b.age, b.fuel_fraction(), b.max_intensity)
	assert_almost_eq(heat.call(Vector2i(3, 3)), _manager.profile.max_intensity_max, 0.001)
	assert_eq(heat.call(Vector2i(5, 3)), 0.0, "any other fire starts as kindling")


## Grass at `cell` on real terrain art, so FireManager can burn it. A `rise` makes it a slope.
func _put_grass(cell: Vector2i, altitude: int = 0, rise: Vector2i = Vector2i.ZERO) -> void:
	if _layer.tile_set == null:
		_layer.tile_set = load("res://resources/tiles/base_tileset.tres")
	_manager._grid = _grid
	_manager.spawn_vfx = false
	var top: int = altitude if rise == Vector2i.ZERO else altitude + 1
	_grid._test_put(cell, CellData.make_walkable(_layer, &"FLAT", rise, altitude, top))
	_layer.set_cell(cell, TileSlots.SOURCE_GRASS, _grass_tile())


func _grass_tile() -> Vector2i:
	return (_layer.tile_set.get_source(TileSlots.SOURCE_GRASS) as TileSetAtlasSource).get_tile_id(1)


func test_fire_spreads_along_a_terrace_and_never_up_down_or_onto_a_slope() -> void:
	var here := Vector2i(3, 3)
	var level := here + Vector2i(1, 0)
	var above := here + Vector2i(-1, 0)
	var below := here + Vector2i(0, 1)
	var slope := here + Vector2i(0, -1)
	_put_grass(here, 2)
	_put_grass(level, 2)
	_put_grass(above, 4)
	_put_grass(below, 0)
	_put_grass(slope, 2, Vector2i(0, -1))
	var fire := Grids.burn(_layer, _grass_tile(), 1000.0, 1000.0)
	fire.age = 1000.0
	_manager._burning[here] = fire
	for _step in 400:
		_manager._advance_burns(0.25, 0.0, 0.25)
	assert_ne(_layer.get_cell_source_id(level), TileSlots.SOURCE_GRASS, "control: the level neighbour burnt")
	var spared: Dictionary[String, Vector2i] = {"above": above, "below": below, "on the slope": slope}
	for where in spared:
		assert_eq(_layer.get_cell_source_id(spared[where]), TileSlots.SOURCE_GRASS,
				"the grass %s must not catch" % where)


func test_a_fire_on_a_slope_does_not_spread() -> void:
	var here := Vector2i(3, 3)
	_put_grass(here, 2, Vector2i(0, -1))
	for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		_put_grass(here + d, 2)
	var fire := Grids.burn(_layer, _grass_tile(), 1000.0, 1000.0)
	fire.age = 1000.0
	_manager._burning[here] = fire
	for _step in 400:
		_manager._advance_burns(0.25, 0.0, 0.25)
	assert_eq(_manager.stats_spread_ignitions, 0)


# Against the real ClimateController, which FireManager finds by group and method name.
func test_a_dry_climate_lights_fires_and_a_soaked_one_does_not() -> void:
	for x in 10:
		for y in 10:
			_put_grass(Vector2i(x, y))
	_manager._time_manager = null   # noon, any day
	_manager.profile = _manager.profile.duplicate()
	_manager.profile.ignition_rate_per_sample = 0.05
	_manager.rng.seed = 7
	var climate := ClimateController.new()
	add_child_autofree(climate)
	climate.ignition_mult_at_zero = 0.0
	climate.ignition_mult_at_one = 1.0

	climate.dryness = 0.0
	for _roll in 200:
		_manager._roll_ignitions()
	assert_eq(_manager.stats_ignitions, 0, "a multiplier of 0 lights nothing")

	climate.dryness = 1.0
	for _roll in 200:
		_manager._roll_ignitions()
	assert_gt(_manager.stats_ignitions, 0, "the same rolls in a dry one do")


func test_dousing_a_fire_puts_the_same_grass_back() -> void:
	var cell := Vector2i(3, 3)
	_put_grass(cell)
	assert_true(_manager.ignite(cell))
	assert_eq(_layer.get_cell_source_id(cell), TileSlots.SOURCE_DIRT, "control: dirt under the flames")
	assert_true(_manager.extinguish(cell))
	assert_eq(_layer.get_cell_source_id(cell), TileSlots.SOURCE_GRASS)
	assert_eq(_layer.get_cell_atlas_coords(cell), _grass_tile(), "the tile it was, not just any grass")
