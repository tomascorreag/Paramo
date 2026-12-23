extends GutTest

# ===========================================================================
# Fauna — habitat, abundance and home placement (FaunaSpawner's static plan)
# ===========================================================================

const CONEJO: AnimalSpeciesData = preload("res://resources/fauna/conejo.tres")
const _W: int = 24
const _H: int = 24


func _grid(altitude: int, biome: int = TerrainCell.Biome.GRASS) -> TerrainGrid:
	var g := TerrainGrid.new(_W, _H)
	for y in _H:
		for x in _W:
			var c := TerrainCell.new()
			c.kind = TerrainCell.Kind.GROUND
			c.biome = biome
			c.ground_shape = TerrainCell.GroundShape.FULL_CUBE
			c.altitude = altitude
			g.set_cell(x, y, c)
	g.ecosystem = ObjectPainter.profile_by_id(&"chingaza")
	return g


func _rng(s: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = s
	return r


func test_conejo_lives_on_all_three_mountains() -> void:
	# fauna.md: Ch likely (confirmed by the Chingaza mammal guide), Gu yes, Ne yes.
	for p in ObjectPainter.profiles():
		assert_gt(p.fauna_scale_for(&"conejo"), 0.0, String(p.id))


func test_habitat_is_grass_first_never_rock_or_snow() -> void:
	assert_eq(CONEJO.base_suitability(TerrainCell.Biome.GRASS, 10), 1.0)
	assert_between(CONEJO.base_suitability(TerrainCell.Biome.DIRT, 10), 0.01, 0.99)
	assert_eq(CONEJO.base_suitability(TerrainCell.Biome.ROCK, 10), 0.0)
	assert_eq(CONEJO.base_suitability(TerrainCell.Biome.SNOW, 10), 0.0)


func test_altitude_band_tops_out_at_h21() -> void:
	# fauna.md: 2000–3800 m, h <= 21.
	assert_eq(CONEJO.altitude_term(21), 1.0)
	assert_lt(CONEJO.altitude_term(27), 0.2, "two sigma above the band")
	assert_lt(CONEJO.altitude_term(32), 0.01)


func test_frailejon_cover_raises_suitability() -> void:
	var g := _grid(10)
	g.at(10, 10).object_kind = &"frailejon"
	var suit := FaunaSpawner.suitability_map(g, CONEJO)
	assert_false(suit.has(Vector2i(10, 10)), "a frailejón occupies its cell")
	assert_almost_eq(float(suit[Vector2i(11, 11)]), 1.0 + CONEJO.shelter_bonus, 0.0001)
	assert_almost_eq(float(suit[Vector2i(20, 20)]), 1.0, 0.0001)


func test_count_follows_habitat_and_cap() -> void:
	var g := _grid(10)
	var suit := FaunaSpawner.suitability_map(g, CONEJO)
	var expected := FaunaSpawner.expected_count(CONEJO, suit, 1.0)
	assert_almost_eq(expected, _W * _H / 100.0 * CONEJO.per_100_suitable_cells, 0.001)
	# Rounded stochastically: floor or ceil, never anything else.
	for s in 20:
		var homes := FaunaSpawner.plan_homes(g, [CONEJO] as Array[AnimalSpeciesData], _rng(s))
		assert_between(homes.size(), mini(int(floor(expected)), CONEJO.max_per_map),
				mini(int(ceil(expected)), CONEJO.max_per_map))


func test_cap_binds_on_a_huge_meadow() -> void:
	var g := TerrainGrid.new(80, 80)
	for y in 80:
		for x in 80:
			var c := TerrainCell.new()
			c.kind = TerrainCell.Kind.GROUND
			c.ground_shape = TerrainCell.GroundShape.FULL_CUBE
			c.altitude = 10
			g.set_cell(x, y, c)
	g.ecosystem = ObjectPainter.profile_by_id(&"chingaza")
	var homes := FaunaSpawner.plan_homes(g, [CONEJO] as Array[AnimalSpeciesData], _rng(1))
	assert_eq(homes.size(), CONEJO.max_per_map)


func test_no_rabbits_on_bare_rock_or_where_absent() -> void:
	var rock := _grid(10, TerrainCell.Biome.ROCK)
	assert_eq(FaunaSpawner.plan_homes(rock, [CONEJO] as Array[AnimalSpeciesData], _rng(1)).size(), 0)
	var g := _grid(10)
	g.ecosystem = EcosystemProfile.new()
	assert_eq(FaunaSpawner.plan_homes(g, [CONEJO] as Array[AnimalSpeciesData], _rng(1)).size(), 0)


func test_homes_are_spaced_and_deterministic() -> void:
	var g := _grid(10)
	var a := FaunaSpawner.plan_homes(g, [CONEJO] as Array[AnimalSpeciesData], _rng(7))
	var b := FaunaSpawner.plan_homes(g, [CONEJO] as Array[AnimalSpeciesData], _rng(7))
	assert_eq(str(a), str(b))
	for i in a.size():
		for j in range(i + 1, a.size()):
			var p: Vector2i = a[i][1]
			var q: Vector2i = a[j][1]
			assert_gte(maxi(absi(p.x - q.x), absi(p.y - q.y)), CONEJO.min_home_spacing)


# --- Behaviour, on a flat 12x12 pathfinder with a real isometric layer -------

func _world(size: int) -> Array:
	var pf := Pathfinder.new()
	pf._grid = TileGrid.new()
	var layer := TileMapLayer.new()
	var ts := TileSet.new()
	ts.tile_shape = TileSet.TILE_SHAPE_ISOMETRIC
	ts.tile_layout = TileSet.TILE_LAYOUT_DIAMOND_DOWN
	ts.tile_size = Vector2i(32, 16)
	layer.tile_set = ts
	pf.tile_map_layers = [layer] as Array[TileMapLayer]
	for x in size:
		for y in size:
			pf._grid._test_put(Vector2i(x, y),
					CellData.make_walkable(null, &"FLAT", Vector2i.ZERO, 0, 0))
	var host := Node2D.new()
	add_child_autofree(host)
	var a := CONEJO.scene.instantiate() as Animal
	host.add_child(a)
	a.setup(CONEJO, pf, _rng(5), Vector2i(size / 2, size / 2))
	autofree(pf)
	autofree(layer)
	return [a, pf]


func _manhattan(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)


func test_wanders_but_stays_near_home() -> void:
	var a: Animal = _world(12)[0]
	var visited: Dictionary = {}
	for _i in 60 * 30:
		a.tick(1.0 / 60.0, Pathfinder.NO_CELL)
		visited[a.current_cell] = true
		# Targets are within home_radius walk cost; a shortest path between two of
		# them can pass a corner of their bounding box, up to twice that.
		assert_lte(_manhattan(a.current_cell, a.home_cell), 2 * int(CONEJO.home_radius))
	assert_gt(visited.size(), 2, "it moved about")


func test_flees_from_a_close_player_and_faster() -> void:
	var a: Animal = _world(12)[0]
	var player := a.current_cell + Vector2i(1, 0)
	var base_fps := a.walk_fps
	a.tick(1.0 / 60.0, player)
	assert_eq(a.state, Animal.State.FLEEING)
	assert_almost_eq(a.walk_fps, base_fps * CONEJO.flee_fps_scale, 0.001)
	for _i in 60 * 10:
		a.tick(1.0 / 60.0, Pathfinder.NO_CELL)
		if a.state != Animal.State.FLEEING:
			break
	assert_gt(_manhattan(a.current_cell, player), CONEJO.flee_distance)
	assert_almost_eq(a.walk_fps, base_fps, 0.001, "back to its hop rate")


func test_a_cornered_animal_does_not_search_every_frame() -> void:
	var a: Animal = _world(1)[0]
	a.tick(1.0 / 60.0, Vector2i(1, 0))
	assert_eq(a.state, Animal.State.IDLE)
	assert_gt(a._flee_cooldown, 0.0)


# --- Activity: time of day, season, rain -----------------------------------

func _mean(dry: bool, h0: float, h1: float) -> float:
	var s := 0.0
	var n := 0
	var h := h0
	while h < h1:
		s += CONEJO.activity(h, dry, 0.0)
		n += 1
		h += 0.25
	return s / n


func test_hour_keys_interpolate_and_wrap_midnight() -> void:
	var keys := PackedVector2Array([Vector2(2, 1.0), Vector2(14, 0.0), Vector2(22, 0.5)])
	assert_almost_eq(AnimalSpeciesData.sample_hours(keys, 8.0), 0.5, 0.0001)
	assert_almost_eq(AnimalSpeciesData.sample_hours(keys, 0.0), 0.75, 0.0001, "22h→2h wraps")
	assert_almost_eq(AnimalSpeciesData.sample_hours(keys, 24.0 + 8.0), 0.5, 0.0001)


func test_conejo_is_nocturnal_in_both_seasons() -> void:
	# Viteri-Basso & Zug 2026: main activity 18:00–06:00.
	for dry in [true, false]:
		assert_gt(_mean(dry, 19.0, 24.0) + _mean(dry, 0.0, 5.0),
				4.0 * _mean(dry, 8.0, 16.0), "dry=%s" % dry)


func test_dry_season_peaks_late_night_wet_season_early_night() -> void:
	# Same source: dry-season peak 02:00–04:00; rainy-season peak 18:00–20:00,
	# with less activity through the night.
	assert_gt(_mean(true, 2.0, 4.0), _mean(true, 18.0, 20.0))
	assert_gt(_mean(false, 18.0, 20.0), _mean(false, 2.0, 4.0))
	assert_lt(_mean(false, 21.0, 24.0) + _mean(false, 0.0, 6.0),
			_mean(true, 21.0, 24.0) + _mean(true, 0.0, 6.0))


func test_rain_scales_activity() -> void:
	var dry_night := CONEJO.activity(3.0, true, 0.0)
	assert_almost_eq(CONEJO.activity(3.0, true, 1.0), dry_night * CONEJO.rain_activity_scale, 0.0001)
	assert_lt(CONEJO.activity(3.0, true, 0.5), dry_night)


## A world rect of `half` px either side of `cell`'s centre: a stand-in camera.
func _view_on(pf: Pathfinder, cell: Vector2i, half: Vector2) -> Rect2:
	var c: Vector2 = pf.cell_to_world(cell)
	return Rect2(c - half, half * 2.0)


func test_the_rabbit_fades() -> void:
	assert_eq(CONEJO.appearance, AnimalSpeciesData.Appearance.FADE)


func test_fading_animal_goes_home_and_fades_out_in_view() -> void:
	var w := _world(12)
	var a: Animal = w[0]
	var view := _view_on(w[1], a.home_cell, Vector2(400, 200))   # whole world
	a.place_at(a.home_cell + Vector2i(3, 0))
	var last := 1.0
	var partial := 0
	for _i in 60 * 15:
		a.tick(1.0 / 60.0, Pathfinder.NO_CELL, 0.0, view)
		assert_lte(last - a.modulate.a, 0.05, "no pop")
		last = a.modulate.a
		if last > 0.0 and last < 1.0:
			partial += 1
			assert_false(a.is_moving(), "stands still while it fades")
			assert_almost_eq(float(a._shadow_material.get_shader_parameter(&"shadow_color").a),
					a._shadow_color.a * last, 0.001, "the shadow goes with it")
		if not a.is_out():
			break
	assert_eq(a.state, Animal.State.HIDDEN)
	assert_false(a.visible)
	assert_eq(a.current_cell, a.home_cell)
	assert_between(partial, 25, 32, "half a second at 60 Hz")


func test_fading_animal_fades_in_at_home_in_view() -> void:
	var w := _world(12)
	var a: Animal = w[0]
	var view := _view_on(w[1], a.home_cell, Vector2(400, 200))
	a.hide_now()
	a.tick(1.0 / 60.0, a.home_cell + Vector2i(1, 0), 1.0, view)
	assert_eq(a.state, Animal.State.HIDDEN, "not with the player on the doorstep")
	a.tick(1.0 / 60.0, Pathfinder.NO_CELL, 1.0, view)
	assert_true(a.visible)
	assert_lt(a.modulate.a, 0.05, "starts transparent")
	for _i in 40:
		a.tick(1.0 / 60.0, Pathfinder.NO_CELL, 1.0, view)
	assert_almost_eq(a.modulate.a, 1.0, 0.0001)


func test_a_fade_out_can_turn_back() -> void:
	var w := _world(12)
	var a: Animal = w[0]
	var view := _view_on(w[1], a.home_cell, Vector2(400, 200))
	for _i in 15:
		a.tick(1.0 / 60.0, Pathfinder.NO_CELL, 0.0, view)
	assert_eq(a.state, Animal.State.HIDING)
	for _i in 60:
		a.tick(1.0 / 60.0, Pathfinder.NO_CELL, 1.0, view)
	assert_true(a.is_out())
	assert_almost_eq(a.modulate.a, 1.0, 0.0001)


func test_abundance_scales_count_and_cap() -> void:
	var g := _grid(10)
	var list := [CONEJO] as Array[AnimalSpeciesData]
	var expected := _W * _H / 100.0 * CONEJO.per_100_suitable_cells * 5.0
	assert_gt(expected, float(CONEJO.max_per_map), "past the unscaled cap")
	assert_between(FaunaSpawner.plan_homes(g, list, _rng(3), 5.0).size(),
			int(floor(expected)), int(ceil(expected)))


# --- OFF_SCREEN species: the conejo's body with the other setting ------------

func _off_screen_world(size: int) -> Array:
	var w := _world(size)
	var data := CONEJO.duplicate() as AnimalSpeciesData
	data.appearance = AnimalSpeciesData.Appearance.OFF_SCREEN
	(w[0] as Animal).species = data
	return w


func test_unseen_animal_goes_in_where_it_stands() -> void:
	var a: Animal = _world(12)[0]
	for _i in 60 * 8:
		a.tick(1.0 / 60.0, Pathfinder.NO_CELL, 1.0)
	assert_true(a.visible)
	a.tick(1.0 / 60.0, Pathfinder.NO_CELL, 0.0)   # empty view: nobody watching
	assert_eq(a.state, Animal.State.HIDDEN)
	assert_false(a.visible)


func test_seen_animal_walks_out_of_view_before_it_goes_in() -> void:
	var w := _off_screen_world(30)
	var a: Animal = w[0]
	var pf: Pathfinder = w[1]
	var view := _view_on(pf, a.home_cell, Vector2(80, 40))
	assert_true(a.cell_seen(a.home_cell, view), "home is on screen")
	var steps := 0
	while a.is_out() and steps < 60 * 30:
		a.tick(1.0 / 60.0, Pathfinder.NO_CELL, 0.0, view)
		if not a.visible:
			assert_false(a.cell_seen(a.current_cell, view), "vanished in view")
		steps += 1
	assert_eq(a.state, Animal.State.HIDDEN, "found a way out of view")
	assert_false(a.cell_seen(a.current_cell, view))
	assert_ne(a.current_cell, a.home_cell, "home was on screen, so not at home")


func test_hidden_animal_waits_while_its_home_is_on_screen() -> void:
	var w := _off_screen_world(30)
	var a: Animal = w[0]
	var pf: Pathfinder = w[1]
	var view := _view_on(pf, a.home_cell, Vector2(80, 40))
	a.hide_now()
	for _i in 60 * 5:
		a.tick(1.0 / 60.0, a.current_cell + Vector2i(1, 0), 1.0, view)
	assert_eq(a.state, Animal.State.HIDDEN, "no popping out on screen")
	var away := _view_on(pf, Vector2i(0, 0), Vector2(40, 20))
	a.tick(1.0 / 60.0, Pathfinder.NO_CELL, 1.0, away)
	assert_true(a.is_out())
	assert_true(a.visible)
	assert_eq(a.current_cell, a.home_cell, "comes out of its own burrow")


func test_cornered_in_view_it_stays_out_rather_than_vanish() -> void:
	var w := _off_screen_world(8)
	var a: Animal = w[0]
	var pf: Pathfinder = w[1]
	var view := _view_on(pf, a.home_cell, Vector2(400, 200))   # whole world
	for _i in 60 * 10:
		a.tick(1.0 / 60.0, Pathfinder.NO_CELL, 0.0, view)
		assert_true(a.visible)
	assert_true(a.is_out())


func test_hysteresis_keeps_an_animal_out_near_its_threshold() -> void:
	var a: Animal = _world(12)[0]
	a.activity_threshold = 0.5
	a.tick(1.0 / 60.0, Pathfinder.NO_CELL, 0.6)
	assert_true(a.wants_out(0.47), "out: stays out a little under")
	a.hide_now()
	assert_false(a.wants_out(0.47), "in: needs the full threshold")


func test_animal_scene_is_built_from_its_baked_sheet() -> void:
	var a := CONEJO.scene.instantiate() as Animal
	assert_not_null(a, "conejo.tscn is an Animal")
	assert_not_null(a.sheet, "with a MotionSheet")
	assert_gte(a.sheet.anim_index("hop_se"), 0)
	a.free()
