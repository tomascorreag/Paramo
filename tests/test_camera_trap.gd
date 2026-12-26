extends GutTest

# ===========================================================================
# Camera trap — what trips it, what lands on its card, and the viewer
# ===========================================================================

const CONEJO: AnimalData = preload("res://resources/fauna/conejo.tres")
const TRAP_SCENE: PackedScene = preload("res://scenes/objects/camera_trap.tscn")
const SIZE: int = 16
const TRAP_CELL := Vector2i(4, 4)

var pf: Pathfinder
var host: Node2D
var trap: CameraTrap
var rabbit: Animal


func before_each() -> void:
	pf = Pathfinder.new()
	pf._grid = TileGrid.new()
	var layer := TileMapLayer.new()
	var ts := TileSet.new()
	ts.tile_shape = TileSet.TILE_SHAPE_ISOMETRIC
	ts.tile_layout = TileSet.TILE_LAYOUT_DIAMOND_DOWN
	ts.tile_size = Vector2i(32, 16)
	layer.tile_set = ts
	pf.tile_map_layers = [layer] as Array[TileMapLayer]
	for x in SIZE:
		for y in SIZE:
			_flat(Vector2i(x, y), 0)
	autofree(pf)
	autofree(layer)
	host = Node2D.new()
	add_child_autofree(host)
	rabbit = _animal(Vector2i(12, 12))
	trap = _trap(TRAP_CELL)


func after_each() -> void:
	get_tree().paused = false
	TranslationServer.set_locale("en_GB")


func _flat(cell: Vector2i, alt: int) -> void:
	pf._grid._test_put(cell, CellData.make_walkable(null, &"FLAT", Vector2i.ZERO, alt, alt))


func _animal(cell: Vector2i) -> Animal:
	var a := CONEJO.scene.instantiate() as Animal
	host.add_child(a)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	a.setup(CONEJO, pf, rng, cell)
	return a


# The pathfinder is not in the tree (its _ready would rebuild the grid from the
# empty layer), so it is handed over instead of found by group.
func _trap(cell: Vector2i) -> CameraTrap:
	var t := TRAP_SCENE.instantiate() as CameraTrap
	t.cell = cell
	host.add_child(t)
	t.set_process(false)
	t._pathfinder = pf
	t.claim_cells()
	return t


func _ctx(player_cell: Vector2i, cell: Vector2i) -> ActionContext:
	var c := ActionContext.new()
	c.cell = cell
	c.player_cell = player_cell
	c.pathfinder = pf
	c.tile = pf._grid.get_tile(cell)
	c.tile_interaction = autofree(TileInteractionController.new())
	return c


func _rest() -> void:
	trap._cooldown_left = 0.0


# --- Triggering -------------------------------------------------------------

func test_a_rabbit_in_range_is_photographed() -> void:
	trap.watch([rabbit])
	assert_eq(trap.captures.size(), 0, "eight cells away is out of range")
	rabbit.place_at(TRAP_CELL + Vector2i(CameraTrap.RANGE, 0))
	trap.watch([rabbit])
	assert_eq(trap.captures.size(), 1)
	assert_eq(trap.captures[0]["species"], CONEJO)
	assert_true(trap._glow.visible, "a picture flashes")
	rabbit.place_at(TRAP_CELL + Vector2i(CameraTrap.RANGE + 1, 0))
	assert_false(trap.sees(rabbit))


func test_an_animal_in_its_burrow_is_not() -> void:
	rabbit.place_at(TRAP_CELL + Vector2i(1, 0))
	rabbit.hide_now()
	trap.watch([rabbit])
	assert_eq(trap.captures.size(), 0)


func test_ground_far_above_is_out_of_shot() -> void:
	var up := TRAP_CELL + Vector2i(1, 0)
	_flat(up, int(CameraTrap.ALTITUDE_RANGE) + 2)
	rabbit.place_at(up)
	assert_false(trap.sees(rabbit))


func test_one_picture_per_visit() -> void:
	var near := TRAP_CELL + Vector2i(1, 0)
	rabbit.place_at(near)
	for _i in 5:
		trap.watch([rabbit])
		_rest()
	assert_eq(trap.captures.size(), 1, "staying put takes no more")
	rabbit.place_at(Vector2i(12, 12))
	trap.watch([rabbit])
	rabbit.place_at(near)
	trap.watch([rabbit])
	assert_eq(trap.captures.size(), 2, "coming back does")


func test_an_arrival_during_the_cooldown_is_caught_after_it() -> void:
	rabbit.place_at(TRAP_CELL + Vector2i(1, 0))
	trap.watch([rabbit])
	var second := _animal(TRAP_CELL + Vector2i(0, 1))
	trap.watch([rabbit, second])
	assert_eq(trap.captures.size(), 1, "the camera is resting")
	_rest()
	trap.watch([rabbit, second])
	assert_eq(trap.captures.size(), 2)


func test_tick_finds_the_spawner_and_polls_it() -> void:
	var spawner := FaunaSpawner.new()
	add_child_autofree(spawner)
	spawner.set_process(false)
	rabbit.place_at(TRAP_CELL + Vector2i(1, 0))
	spawner._live.append(rabbit)
	trap.tick(CameraTrap.POLL)
	assert_eq(trap.captures.size(), 1)
	spawner._live.clear()


func test_a_species_with_no_photographs_does_not_trip_it() -> void:
	assert_false(trap.take_picture(AnimalData.new()))
	assert_eq(trap.captures.size(), 0)
	assert_false(trap._glow.visible)


# --- The card ---------------------------------------------------------------

func test_new_pictures_show_the_marker_until_seen() -> void:
	assert_false(trap._marker.visible)
	trap.take_picture(CONEJO)
	trap.take_picture(CONEJO)
	assert_eq(trap.unfound_count(), 2)
	assert_true(trap._marker.visible)
	trap.mark_found(trap.captures[0])
	assert_true(trap._marker.visible, "one is still new")
	trap.mark_found(trap.captures[1])
	assert_false(trap._marker.visible)


func test_a_full_card_drops_the_oldest() -> void:
	trap.take_picture(CONEJO)
	var first: Dictionary = trap.captures[0]
	first["tag"] = true
	for _i in CameraTrap.CARD_SIZE:
		trap.take_picture(CONEJO)
	assert_eq(trap.captures.size(), CameraTrap.CARD_SIZE)
	for c: Dictionary in trap.captures:
		assert_false(c.has("tag"))


func test_photographs_rotate() -> void:
	var two := AnimalData.new()
	var a := TrapPhotoData.new()
	var b := TrapPhotoData.new()
	two.trap_photos = [a, b] as Array[TrapPhotoData]
	for _i in 3:
		trap.take_picture(two)
	assert_eq(trap.captures.map(func(c: Dictionary) -> TrapPhotoData: return c["photo"]), [a, b, a])


func test_the_picture_matches_the_time_of_day() -> void:
	var mixed := AnimalData.new()
	var night := TrapPhotoData.new()
	var day_a := TrapPhotoData.new()
	var day_b := TrapPhotoData.new()
	day_a.daylight = true
	day_b.daylight = true
	mixed.trap_photos = [night, day_a, day_b] as Array[TrapPhotoData]
	var before: float = TimeManager.time_of_day
	for hour: float in [12.0, 1.0, 13.0, 2.0, 14.0]:
		TimeManager.time_of_day = hour / 24.0
		trap.take_picture(mixed)
	TimeManager.time_of_day = before
	assert_eq(trap.captures.map(func(c: Dictionary) -> TrapPhotoData: return c["photo"]),
			[day_a, night, day_b, night, day_a], "night pictures do not use up the day's turn")


func test_the_conejo_has_pictures_for_both_halves_of_the_day() -> void:
	for light: bool in [true, false]:
		assert_true(CONEJO.trap_photos.any(func(p: TrapPhotoData) -> bool: return p.daylight == light))


## CC BY ships on the condition that the photographer is named.
func test_every_trap_photograph_is_credited_and_lossy() -> void:
	for file: String in DirAccess.get_files_at("res://resources/fauna"):
		if not file.ends_with(".tres"):
			continue
		var data := load("res://resources/fauna/" + file) as AnimalData
		if data == null:
			continue  # a baked MotionSheet
		assert_ne(String(data.species.name_key), "", "%s: the viewer prints its name" % file)
		for p: TrapPhotoData in data.trap_photos:
			assert_not_null(p.texture, file)
			assert_not_null(p.credit, "%s: nobody is named for it" % file)
			if p.credit != null:
				assert_ne(p.credit.author, "", file)
				assert_ne(p.credit.licence_url(), "", "%s: no such licence" % file)
				assert_string_starts_with(p.credit.source_url, "http")
			var import := FileAccess.get_file_as_string(p.texture.resource_path + ".import")
			assert_string_contains(import, "compress/mode=1")
			assert_true(Rect2(0, 0, 1, 1).encloses(p.subject), "%s: the animal is in the picture" % file)
			assert_gt(p.subject.get_area(), 0.0, "%s: nowhere to click" % file)
			assert_almost_eq(p.texture.get_size().aspect(), CameraTrapViewer.PHOTO_SIZE.aspect(), 0.01,
					"%s: stretched by the viewer" % file)
			var size := CameraTrapViewer.PHOTO_SIZE
			assert_true(CameraTrapViewer.VISIBLE.encloses(Rect2(p.subject.position * size, p.subject.size * size)),
					"%s: part of the animal is behind the monitor's casing" % file)


# --- Actions ----------------------------------------------------------------

func test_build_is_offered_on_open_ground_only() -> void:
	var build := ActionBuildCameraTrap.new()
	var player := TRAP_CELL + Vector2i(0, 1)
	assert_true(build.is_available(_ctx(player, TRAP_CELL + Vector2i(1, 1))))
	assert_false(build.is_available(_ctx(player, TRAP_CELL)), "the cell is taken")


func _remove_action() -> TileAction:
	for action: TileAction in TileInteractionController._all_actions():
		if action.id == &"remove_camera_trap":
			return action
	return null


func test_view_and_remove_work_beside_it_and_on_it() -> void:
	for action: TileAction in [ActionViewCameraTrap.new(), _remove_action()]:
		assert_true(action.is_available(_ctx(TRAP_CELL + Vector2i(1, 1), TRAP_CELL)))
		assert_true(action.is_available(_ctx(TRAP_CELL, TRAP_CELL)))
		assert_false(action.is_available(_ctx(TRAP_CELL + Vector2i(2, 0), TRAP_CELL)))
		assert_false(action.is_available(_ctx(TRAP_CELL, TRAP_CELL + Vector2i(1, 0))))


func test_the_mark_stays_up_while_an_animal_is_unfound() -> void:
	assert_false(trap._marker.visible)
	trap.take_picture(CONEJO)
	assert_true(trap._marker.visible)
	trap.mark_found(trap.captures[0])
	assert_false(trap._marker.visible)


func test_it_does_not_block_but_refuses_structures() -> void:
	assert_true(pf._grid.is_walkable(TRAP_CELL))
	assert_true(pf._grid.held_cells().has(TRAP_CELL))


func test_controller_places_charges_and_removes() -> void:
	var world := Node2D.new()
	add_child_autofree(world)
	var unlocks := UnlockState.new()
	add_child_autofree(unlocks)
	var ctl := TileInteractionController.new()
	ctl.pathfinder = pf
	ctl.world = world
	add_child_autofree(ctl)
	ctl.set_process(false)
	var cell := Vector2i(8, 8)
	ResourceLedger.set_amount(&"tokens", 0.0)
	var before: float = ResourceLedger.get_amount(&"tokens")
	ResourceLedger.add(&"tokens", 1.0, &"test")
	ctl.place_camera_trap(cell)
	assert_eq(ResourceLedger.get_amount(&"tokens"), before, "one tile, one token")
	var placed: CameraTrap = null
	for n: Node in world.get_children():
		if n is CameraTrap:
			placed = n
	assert_not_null(placed)
	if placed == null:
		return
	assert_eq(placed.global_position, pf.cell_to_world(cell))
	placed._pathfinder = pf
	placed.claim_cells()
	assert_eq(pf._grid.occupant_at(cell), placed)
	ctl.remove_at(cell)
	assert_null(pf._grid.occupant_at(cell), "free at once, not at the end of the frame")
	assert_true(placed.is_queued_for_deletion())


func test_the_game_starts_with_nothing_unlocked() -> void:
	var unlocks := UnlockState.new()
	add_child_autofree(unlocks)
	assert_eq(unlocks._unlocked.keys(), [])
	unlocks._unlocked[CameraTrap.KIND] = true
	unlocks._on_season_started(0, null)
	assert_eq(unlocks._unlocked.keys(), [], "a new run starts the same way")


func test_placing_the_trap_does_not_finish_the_tutorials_planting_step() -> void:
	var tutorial := TutorialController.new()
	tutorial._strip = TutorialStrip.new()
	add_child_autofree(tutorial._strip)
	autofree(tutorial)
	tutorial._running = true
	tutorial._bought_type = &"frailejon"
	tutorial._on_placed(CameraTrap.KIND, 1)
	assert_eq(tutorial._step_progress, 0)
	assert_false(tutorial._completion_pending)
	tutorial._on_placed(&"frailejon", 1)
	assert_true(tutorial._completion_pending or tutorial._step_progress > 0,
			"the plant it asked for does")


# --- The viewer -------------------------------------------------------------

func _viewer() -> CameraTrapViewer:
	var v := CameraTrapViewer.new()
	add_child_autofree(v)
	return v


func _press(v: CameraTrapViewer, action: StringName) -> void:
	var e := InputEventAction.new()
	e.action = action
	e.pressed = true
	v._input(e)


func test_viewer_pauses_and_both_keys_close_it() -> void:
	var v := _viewer()
	for key: StringName in [&"pause", &"toggle_journal"]:
		v.open(trap)
		assert_true(get_tree().paused)
		assert_true(v.visible)
		_press(v, key)
		assert_false(v.visible)
		assert_false(get_tree().paused)


func test_an_empty_card_says_so() -> void:
	var v := _viewer()
	v.open(trap)
	assert_true(v._empty.visible)
	for key: StringName in [&"ui_right", &"ui_accept"]:
		_press(v, key)
	assert_eq(v._index, -1)
	assert_false(v.is_annotating())
	assert_false(v.is_enlarged())


func _hover(v: CameraTrapViewer, at: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = at
	v._fan._gui_input(e)


func _click_fan(v: CameraTrapViewer, at: Vector2) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.position = at
	v._fan._gui_input(e)


## `n` pictures whose animals have all been found.
func _found(n: int) -> void:
	trap.captures.clear()
	for _i in n:
		trap.take_picture(CONEJO)
	for capture: Dictionary in trap.captures:
		trap.mark_found(capture)


func test_with_nothing_new_it_opens_on_the_polaroids_alone() -> void:
	_found(8)
	var v := _viewer()
	v.open(trap)
	assert_false(v.is_annotating())
	assert_false(v._panel.visible, "the monitor is for new pictures")
	assert_eq(v._fan.count(), 8)
	assert_eq(v._index, 7, "on the latest")
	_press(v, &"ui_up")
	assert_eq(v._index, 6)
	assert_true(v._fan.spread, "the keys open the fan too")
	for _i in 9:
		_press(v, &"ui_left")
	assert_eq(v._index, 0, "the first one")
	_press(v, &"ui_accept")
	assert_true(v.is_enlarged())
	assert_false(v._panel.visible, "an old picture is a polaroid, not on the monitor")
	_press(v, &"pause")
	assert_false(v.is_enlarged(), "one step back")
	assert_true(v.is_open())
	# The headless window is no size to lay a fan out in.
	v._fan.size = Vector2(384, 216)
	_press(v, &"ui_right")
	v._fan.settle()
	# The mouse has not moved since the keys did: what counts is the card seen under it.
	var on_three: Vector2 = v._fan.place(3) + Vector2(0, 30).rotated(v._fan.tilt_of(3))
	assert_ne(v._fan.card_at(on_three), 3, "pushed off its own height")
	_click_fan(v, on_three)
	assert_true(v.is_enlarged())
	assert_eq(v._index, 3)
	_press(v, &"toggle_journal")
	assert_false(v.is_open(), "space closes everything")


func test_a_large_polaroid_shows_the_whole_picture() -> void:
	_found(3)
	var v := _viewer()
	v.open(trap)
	v.enlarge(1)
	assert_false(v._fan.card(1).visible, "it is that card, not a copy")
	v._big._tween.custom_step(1.0)
	assert_eq(v._big.size, Polaroid.LARGE)
	var texture: Texture2D = trap.captures[1]["photo"].texture
	assert_almost_eq(v._big._cut.region.size.x, texture.get_size().x, 0.01 * texture.get_size().x)
	assert_eq(v._big._cut.region.size.y, texture.get_size().y)
	assert_eq(v._big._stamp.text, Polaroid.stamp_of(trap.captures[1]))
	assert_eq(v._big._stamp.modulate.a, 1.0)
	_press(v, &"ui_right")
	assert_eq(v._index, 2)
	assert_true(v.is_enlarged(), "the keys turn to the next one")
	assert_true(v._fan.card(1).visible)
	assert_false(v._fan.card(2).visible)
	v.back()
	v._big._tween.custom_step(1.0)
	assert_true(v._fan.card(2).visible, "back in the fan")
	assert_false(v._big.visible)
	assert_eq(v._fan.mouse_filter, Control.MOUSE_FILTER_STOP, "and the fan takes the mouse again")


func test_clicking_the_animal_on_a_large_polaroid_opens_its_page() -> void:
	_found(1)
	var v := _viewer()
	for on_it: bool in [false, true]:
		v.open(trap)
		v.enlarge(0)
		v._big._tween.custom_step(1.0)
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = true
		var at: Vector2 = trap.captures[0]["photo"].subject.get_center() if on_it else OFF_IT
		e.position = v._big.picture_rect().position + at * v._big.picture_rect().size
		v._big.gui_input.emit(e)
		assert_eq(v.is_open(), not on_it, "anywhere else puts it back")
		assert_false(v.is_enlarged())
		v.close()


func test_a_polaroid_is_never_squashed_on_its_way() -> void:
	_found(1)
	var photo: TrapPhotoData = trap.captures[0]["photo"]
	var p := Polaroid.new(photo)
	autofree(p)
	for i in 11:
		p.size = Polaroid.CARD.lerp(Polaroid.LARGE, i / 10.0)
		assert_almost_eq(p._cut.region.size.aspect(), p.picture_rect().size.aspect(), 0.01)
		assert_true(Rect2(Vector2.ZERO, photo.texture.get_size()).encloses(p._cut.region))


# --- Finding the animal -------------------------------------------------------

const OFF_IT := Vector2(0.05, 0.05)


# The animal in the picture on the monitor: which picture that is depends on the hour.
func _on_it(v: CameraTrapViewer) -> Rect2:
	return (trap.captures[v._new]["photo"] as TrapPhotoData).subject


# What it takes from the found animal to the end of what follows by itself.
const _FOUND_TIME: float = CameraTrapViewer.REVEAL_TIME + PolaroidFan.PRINT_TIME \
		+ CameraTrapViewer.LAND_TIME + 0.4


func _codex() -> SpeciesCodex:
	var c := SpeciesCodex.new()
	add_child_autofree(c)
	return c


# The mouse pressed at one corner of `box`, dragged and let go at the other.
func _drag(v: CameraTrapViewer, box: Rect2) -> void:
	for step: int in 3:
		var e: InputEventMouse = InputEventMouseMotion.new() if step == 1 else InputEventMouseButton.new()
		if e is InputEventMouseButton:
			(e as InputEventMouseButton).button_index = MOUSE_BUTTON_LEFT
			(e as InputEventMouseButton).pressed = step == 0
		e.position = (box.position if step == 0 else box.end) * CameraTrapViewer.PHOTO_SIZE
		v._photo.gui_input.emit(e)


func test_a_new_picture_is_the_first_thing_shown() -> void:
	_codex()
	_found(2)
	trap.take_picture(CONEJO)
	trap.take_picture(CONEJO)
	var v := _viewer()
	v.open(trap)
	assert_true(v.is_annotating())
	assert_eq(v._new, 2, "the oldest new one")
	assert_eq(v._fan.count(), 2, "a new picture has no polaroid yet")
	assert_eq(v._title.text, "UI_TRAP_FIND")
	assert_false(tr("FAUNA_CONEJO") in v._stamp.text, "the name would give it away")
	_press(v, &"ui_right")
	assert_eq(v._new, 3, "a hard one can be left for later")
	_press(v, &"ui_left")
	assert_eq(v._new, 2)
	_press(v, &"pause")
	assert_true(v.is_open(), "one step back, to the polaroids")
	assert_false(v.is_annotating())
	assert_eq(v._fan.mouse_filter, Control.MOUSE_FILTER_STOP)
	v.close()
	assert_true(trap._marker.visible, "the trap keeps calling until it is found")
	v.open(trap)
	assert_true(v.is_annotating(), "and it is there the next time")


func test_with_no_polaroids_to_go_back_to_it_goes_back_to_the_game() -> void:
	trap.take_picture(CONEJO)
	var v := _viewer()
	v.open(trap)
	_press(v, &"pause")
	assert_false(v.is_open())


func test_the_box_is_the_green_of_the_screen_and_lights_up_only_when_right() -> void:
	assert_true(CameraTrapViewer._BOX.modulate_color.is_equal_approx(CameraTrapViewer._GREEN))
	_codex()
	trap.take_picture(CONEJO)
	var v := _viewer()
	v.open(trap)
	_drag(v, Rect2(0.06, 0.05, 0.12, 0.15))
	await get_tree().create_timer(0.2, true).timeout
	assert_eq(v._glow.flash, 0.0, "a wrong box does not flash")
	_drag(v, _on_it(v))
	await get_tree().create_timer(0.2, true).timeout
	assert_gt(v._glow.flash, 0.0)
	v.close()
	assert_eq(v._glow.flash, 0.0)


func test_the_photograph_fills_the_glass() -> void:
	var glass := Rect2(Vector2.ZERO, CameraTrapViewer.GLASS.size)
	assert_true(Rect2(CameraTrapViewer.PHOTO_AT, CameraTrapViewer.PHOTO_SIZE).encloses(glass))
	assert_eq(CameraTrapViewer.VISIBLE, Rect2(-CameraTrapViewer.PHOTO_AT, glass.size))


func test_a_box_in_the_wrong_place_or_the_wrong_size_says_which() -> void:
	var codex := _codex()
	trap.take_picture(CONEJO)
	var v := _viewer()
	v.open(trap)
	_drag(v, Rect2(0.01, 0.01, 0.1, 0.1))
	assert_eq(v._title.text, "UI_TRAP_MISS")
	assert_false(v._ring.visible)
	_drag(v, Rect2(0.0, 0.0, 1.0, 1.0))
	assert_eq(v._title.text, "UI_TRAP_LOOSE", "the whole picture is not an answer")
	assert_false(codex.is_known(&"conejo"))
	assert_eq(trap.unfound_count(), 1)


func test_a_click_is_not_an_answer() -> void:
	trap.take_picture(CONEJO)
	var v := _viewer()
	v.open(trap)
	_drag(v, Rect2(_on_it(v).get_center(), Vector2.ZERO))
	assert_eq(v._title.text, "UI_TRAP_FIND")
	assert_eq(trap.unfound_count(), 1)


func test_how_well_a_box_fits() -> void:
	var p := TrapPhotoData.new()
	p.subject = Rect2(0.4, 0.4, 0.2, 0.2)
	assert_almost_eq(p.match_of(p.subject), 1.0, 0.001)
	assert_almost_eq(p.match_of(Rect2(0.3, 0.3, 0.4, 0.4)), 0.25, 0.001, "twice the size")
	assert_almost_eq(p.match_of(Rect2(0.45, 0.45, 0.1, 0.1)), 0.25, 0.001, "half the size")
	assert_eq(p.match_of(Rect2(0.0, 0.0, 0.3, 0.3)), 0.0)
	assert_eq(p.match_of(Rect2()), 0.0)


## Dragged from any corner, and past the edge of the picture.
func test_every_animal_can_be_boxed_from_any_corner() -> void:
	_codex().discover(&"conejo")
	for photo: TrapPhotoData in CONEJO.trap_photos:
		for flip: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			trap.captures.clear()
			trap.take_picture(CONEJO)
			trap.captures[0]["photo"] = photo
			var v := _viewer()
			v.open(trap)
			var box := photo.subject.grow(0.02)
			var from := box.get_center() - box.size * 0.5 * flip
			_drag(v, Rect2(from, box.size * flip))
			assert_eq(trap.unfound_count(), 0, "%s %s" % [photo.texture.resource_path, flip])
			v.close()


func test_an_annotated_picture_prints_into_the_fan_and_the_next_one_comes_up() -> void:
	_codex().discover(&"conejo")
	_found(1)
	trap.take_picture(CONEJO)
	trap.take_picture(CONEJO)
	var v := _viewer()
	v.open(trap)
	_drag(v, _on_it(v))
	assert_true(tr("FAUNA_CONEJO") in v._stamp.text)
	assert_eq(v._fan.count(), 1, "its name first")
	await get_tree().create_timer(CameraTrapViewer.REVEAL_TIME + 0.3, true).timeout
	assert_eq(v._fan.count(), 2, "then its polaroid")
	assert_eq(v._fan._printing, v._fan.card(1))
	assert_lt(v._fan.card(1).z_index, v._panel.z_index, "from behind the monitor")
	await get_tree().create_timer(PolaroidFan.PRINT_TIME + 0.1, true).timeout
	assert_null(v._fan._printing)
	assert_eq(v._new, 2, "the next new one")
	assert_eq(v._title.text, "UI_TRAP_FIND")
	_drag(v, _on_it(v))
	await get_tree().create_timer(_FOUND_TIME, true).timeout
	assert_true(v.is_open())
	assert_false(v.is_annotating())
	assert_false(v._panel.visible, "nothing new left: only the polaroids")
	assert_eq(v._fan.count(), 3)


func test_a_click_while_it_prints_goes_on_to_the_next_picture() -> void:
	_codex().discover(&"conejo")
	trap.take_picture(CONEJO)
	trap.take_picture(CONEJO)
	var v := _viewer()
	v.open(trap)
	_drag(v, _on_it(v))
	_drag(v, _on_it(v))
	assert_eq(v._new, 0, "not before the polaroid is on its way")
	await get_tree().create_timer(CameraTrapViewer.REVEAL_TIME + 0.3, true).timeout
	_drag(v, Rect2(0.5, 0.5, 0.0, 0.0))
	assert_eq(v._new, 1)
	assert_true(v._fan.is_printing(), "which it still is")
	await get_tree().create_timer(PolaroidFan.PRINT_TIME, true).timeout
	assert_false(v._fan.is_printing())
	assert_eq(v._new, 1, "and its landing changes nothing on the monitor")


## No jump and no stop from the monitor's casing to its place in the fan.
func test_a_polaroid_prints_in_one_smooth_motion() -> void:
	var fan := _fan_of(3)._fan
	var from := Vector2(200, 60)
	var out := Vector2(266, 60)
	fan.print_card(3, trap.captures[0], "", from, out)
	fan._print_tween.kill()
	var card := fan.card(3)
	assert_eq(card.position, from)
	assert_true(card._milk.visible, "not developed yet")
	var last: Vector2 = card.position
	var speed: float = 0.0
	var frames: int = roundi(PolaroidFan.PRINT_TIME * 60.0)
	for f in range(1, frames + 1):
		fan._print_step(f / 60.0, from, out)
		var now: float = card.position.distance_to(last)
		assert_lt(absf(now - speed), 0.35, "frame %d: a jerk" % f)
		if f > 6 and f < frames - 6:
			assert_gt(now, 0.03, "frame %d: stands still" % f)
		speed = now
		last = card.position
	assert_almost_eq(last.distance_to(fan.place(3) - PolaroidFan.CARD * 0.5), 0.0, 0.01, "on its place")
	assert_almost_eq(card.scale.x, 1.0, 0.001)
	fan._land()
	assert_null(fan._printing)
	assert_false(card._milk.visible)
	assert_eq(card.scale, Vector2.ONE)


func test_going_back_during_the_reveal_still_leaves_a_polaroid() -> void:
	_codex().discover(&"conejo")
	trap.take_picture(CONEJO)
	var v := _viewer()
	v.open(trap)
	_drag(v, _on_it(v))
	_press(v, &"pause")
	assert_true(v.is_open())
	assert_eq(v._fan.count(), 1)
	assert_false(v.is_annotating())


func test_finding_it_identifies_it_and_opens_its_page() -> void:
	var codex := _codex()
	var journal := preload("res://scenes/ui/field_journal.tscn").instantiate() as FieldJournal
	add_child_autofree(journal)
	await get_tree().process_frame
	trap.take_picture(CONEJO)
	var v := _viewer()
	v.open(trap)
	_drag(v, _on_it(v))
	assert_true(codex.is_known(&"conejo"))
	assert_true(v._ring.visible)
	assert_true(tr("FAUNA_CONEJO") in v._stamp.text)
	assert_eq(trap.unfound_count(), 0)
	assert_true(v.is_open(), "the found animal is shown before the book")
	# Not wait_seconds: GUT's own clock stops with the tree, which the book pauses.
	await get_tree().create_timer(_FOUND_TIME, true).timeout
	assert_false(v.is_open())
	assert_true(journal.is_open())
	assert_true(journal.shows(&"conejo"))
	assert_true(get_tree().paused, "the book holds the pause the viewer let go")


func test_an_annotated_picture_is_kept_for_the_journal() -> void:
	var codex := _codex()
	trap.take_picture(CONEJO)
	assert_eq(codex.photos_shown().size(), 0)
	var v := _viewer()
	v.open(trap)
	assert_eq(codex.photos_shown(), [trap.captures[0]["photo"]] as Array[PhotoData],
			"on the monitor is shown, for the credits")
	assert_eq(codex.pictures_of(&"conejo").size(), 0, "not before its animal is found")
	_drag(v, _on_it(v))
	assert_eq(codex.pictures_of(&"conejo"), [trap.captures[0]] as Array[Dictionary])
	v.close()
	trap.captures.clear()
	assert_eq(codex.pictures_of(&"conejo").size(), 1, "it outlives the trap's card")
	codex._on_season_started(0, null)
	assert_eq(codex.pictures_of(&"conejo").size(), 0, "but not the run")
	assert_eq(codex.photos_shown().size(), 0)


func test_closing_during_the_reveal_leaves_the_book_shut() -> void:
	var codex := _codex()
	trap.take_picture(CONEJO)
	var v := _viewer()
	v.open(trap)
	_drag(v, _on_it(v))
	_press(v, &"toggle_journal")
	await get_tree().create_timer(_FOUND_TIME, true).timeout
	assert_true(codex.is_known(&"conejo"))
	assert_false(get_tree().paused)


func test_removing_the_viewer_unpauses() -> void:
	var v := CameraTrapViewer.new()
	add_child(v)
	v.open(trap)
	remove_child(v)
	v.free()
	assert_false(get_tree().paused)


func test_every_line_fits_in_both_locales() -> void:
	trap.take_picture(CONEJO)
	trap.captures[0]["day"] = 24
	var v := _viewer()
	v.open(trap)
	for locale: String in ["en_GB", "es_CO"]:
		TranslationServer.set_locale(locale)
		var stamp := Polaroid.stamp_of(trap.captures[0])
		assert_false("UI_" in stamp or "FAUNA_" in stamp or "{" in stamp, stamp)
		for key: String in ["UI_TRAP_FIND", "UI_TRAP_MISS", "UI_TRAP_LOOSE", "UI_TRAP_TITLE", "UI_TRAP_EMPTY"]:
			assert_lt(_width(v._stamp, tr(key)), v._title.size.x)
		trap.captures[0]["time"] = 0.99
		assert_lte(_width(v._stamp, Polaroid.date_of(trap.captures[0])), Polaroid.CARD.x - 2.0, locale)
		for found: bool in [false, true]:
			trap.captures[0]["found"] = found
			var width: float = _width(v._stamp, Polaroid.stamp_of(trap.captures[0]))
			assert_lt(width, CameraTrapViewer.GLASS.size.x, "%s: under the glass" % locale)
			assert_lt(width, Polaroid.LARGE.x - Polaroid.CAPTION_INSET * 2.0, "%s: on the large polaroid" % locale)
		trap.captures[0]["found"] = false


func test_the_views_fit_a_window_smaller_than_the_monitor() -> void:
	# 1080p window on a 1440p monitor: N = 5, a 384x216 view.
	assert_eq(CameraTrapViewer.fit_scale(Vector2(1920, 1080), 5, PolaroidFan.MIN_SIZE), 5)
	for size: Vector2 in [CameraTrapViewer.MONITOR.size, PolaroidFan.MIN_SIZE, Polaroid.LARGE]:
		assert_eq(CameraTrapViewer.fit_scale(Vector2(1920, 1080), 4, size), 4, "never above the world's")
		assert_lt(CameraTrapViewer.fit_scale(Vector2(1280, 720), 5, size), 5)
		assert_eq(CameraTrapViewer.fit_scale(Vector2(200, 100), 2, size), 1)


func test_the_glass_is_where_the_art_is_black() -> void:
	var image := CameraTrapViewer._ART.get_image()
	assert_eq(Rect2(image.get_used_rect()), CameraTrapViewer.MONITOR)
	var black := Rect2i()
	for y in image.get_height():
		for x in image.get_width():
			if image.get_pixel(x, y) == Color.BLACK:
				var here := Rect2i(x, y, 1, 1)
				black = black.merge(here) if black.has_area() else here
	assert_eq(Rect2(black), CameraTrapViewer.GLASS)


func test_the_reticle_replaces_the_pointer_over_the_photograph_only() -> void:
	trap.take_picture(CONEJO)
	var v := _viewer()
	v.open(trap)
	assert_false(v._reticle.visible)
	var move := InputEventMouseMotion.new()
	move.position = Vector2(100, 50)
	v._photo.gui_input.emit(move)
	assert_true(v._reticle.visible)
	assert_eq(v._reticle.position, move.position + v._photo.position, "on the pixel aimed at")
	v._photo.mouse_exited.emit()
	assert_false(v._reticle.visible)
	v._photo.gui_input.emit(move)
	v.close()
	assert_false(v._reticle.visible)


func test_every_polaroid_shows_its_animal() -> void:
	for p: TrapPhotoData in CONEJO.trap_photos:
		var file: String = p.texture.resource_path
		var whole: Vector2 = p.texture.get_size()
		var crop := Polaroid.crop_of(p)
		assert_true(Rect2(Vector2.ZERO, whole).encloses(crop), "%s: inside the picture" % file)
		assert_eq(crop.size.aspect(), 1.0, "%s: not stretched" % file)
		assert_true(crop.encloses(Rect2(p.subject.position * whole, p.subject.size * whole)),
				"%s: the whole animal is on the polaroid" % file)
	var card := _fan_of(1)._fan.card(0)
	assert_eq(card._cut.region, Polaroid.crop_of(trap.captures[0]["photo"]), "the card draws that crop")


## A fan of `n` on the screen a 1080p window shows on a 1440p monitor.
func _fan_of(n: int) -> CameraTrapViewer:
	_found(n)
	var v := _viewer()
	v.open(trap)
	v._fan.size = Vector2(384, 216)
	v._fan.settle()
	return v


func test_the_card_the_mouse_is_on_comes_out_in_front_and_stays_under_it() -> void:
	for n: int in [1, 2, 5, CameraTrap.CARD_SIZE]:
		var fan := _fan_of(n)._fan
		for i in n:
			fan.rest()
			var at := fan.place(i)
			fan.point_at(i)
			assert_eq(fan.card_at(at), i, "the answer does not move the question")
			assert_true(Rect2(fan.place(i) - PolaroidFan.CARD * 0.5, PolaroidFan.CARD).has_point(at))
			assert_eq(fan.tilt_of(i), 0.0, "upright, so on the pixel grid")
			var screen := Rect2(Vector2.ZERO, fan.size)
			assert_true(screen.encloses(Rect2(fan.place(i) - PolaroidFan.CARD * 0.5, PolaroidFan.CARD)))
			for k in n:
				if k == i:
					continue
				assert_lt(fan.card(k).z_index, fan.card(i).z_index)
				assert_gte(absf(fan.place(k).y - fan.place(i).y), fan.room, "it made room")
				if k > 0 and k != i + 1:
					assert_gt(fan.place(k).y, fan.place(k - 1).y, "in order")
				# Some of it is still on the screen.
				assert_true(screen.grow(12.0).has_point(fan.place(k)), "%d of %d, on %d" % [k, n, i])


func test_leaving_the_fan_closes_it_and_a_click_beside_it_goes_back() -> void:
	var v := _fan_of(6)
	_hover(v, v._fan.place(3))
	assert_true(v._fan.spread)
	assert_eq(v._index, 3)
	_hover(v, Vector2(100, 100))
	assert_false(v._fan.spread)
	_click_fan(v, Vector2(100, 100))
	assert_false(v.is_open())


func test_the_polaroids_lie_over_the_world_with_nothing_behind_them() -> void:
	var v := _fan_of(3)
	assert_eq(v._dim.color.a, 0.0)
	v.enlarge(0)
	v._big._tween.custom_step(1.0)
	assert_gt(v._dim.color.a, 0.0)
	v.close()
	trap.take_picture(CONEJO)
	v.open(trap)
	v._slide_tween.custom_step(1.0)
	assert_gt(v._dim.color.a, 0.0, "the photograph is searched in peace")


# --- The range on the ground --------------------------------------------------

func test_the_outlined_cells_are_the_ones_it_photographs() -> void:
	assert_true(trap.covers(TRAP_CELL + Vector2i(CameraTrap.RANGE, 0)))
	assert_true(trap.covers(TRAP_CELL + Vector2i(3, 4)), "five tiles in a straight line")
	assert_true(trap.covers(TRAP_CELL + Vector2i(CameraTrap.RANGE, 2)), "no lone tile at the ends")
	assert_false(trap.covers(TRAP_CELL + Vector2i(4, 4)), "the corners are cut")
	_flat(TRAP_CELL + Vector2i(2, 2), int(CameraTrap.ALTITUDE_RANGE) + 2)
	assert_false(trap.covers(TRAP_CELL + Vector2i(2, 2)), "too high above it")
	var cells := trap.area_cells()
	for x in SIZE:
		for y in SIZE:
			rabbit.place_at(Vector2i(x, y))
			assert_eq(cells.has(Vector2i(x, y)), trap.sees(rabbit), "%d,%d" % [x, y])


func _bounds(line: Dictionary[Vector2i, bool]) -> Rect2i:
	var out := Rect2i(line.keys()[0] as Vector2i, Vector2i.ONE)
	for p: Vector2i in line:
		out = out.merge(Rect2i(p, Vector2i.ONE))
	return out


func test_the_line_runs_along_the_tile_edges_and_up_a_terrace() -> void:
	var one: Array[Vector2i] = [Vector2i(8, 8)]
	var flat := CellOutline.border_pixels(one, pf)
	assert_eq(flat.size(), 4 * 16, "four sides, one pixel per column, nothing upright")
	assert_eq(_bounds(flat).size, Vector2i(32, 16))
	assert_eq(Vector2(_bounds(flat).get_center()), pf.cell_to_world(one[0]).round())
	var two: Array[Vector2i] = [Vector2i(8, 8), Vector2i(9, 8)]
	var level := CellOutline.border_pixels(two, pf).size()
	_flat(Vector2i(9, 8), 2)
	assert_gt(CellOutline.border_pixels(two, pf).size(), level, "the step is joined up")


func test_the_line_fades_out_on_both_sides() -> void:
	var outline := CellOutline.new()
	add_child_autofree(outline)
	outline.show_cells([Vector2i(8, 8)] as Array[Vector2i], pf)
	var image := outline._texture.get_image()
	# Down the middle column: outside, over the top corner, and into the tile.
	var middle: int = floori(image.get_width() / 2.0)
	var alphas: Array[float] = []
	for y in 9:
		alphas.append(image.get_pixel(middle, y).a)
	var peak: int = alphas.find(alphas.max())
	assert_almost_eq(alphas[peak], 1.0, 0.01)
	for y in range(1, peak + 1):
		assert_gt(alphas[y], alphas[y - 1])
	assert_lt(alphas[8], 1.0)
	outline.show_cells([] as Array[Vector2i], pf)
	assert_false(outline.visible, "a thing with no area gets no line")


func test_no_icon_is_blank() -> void:
	# An atlas region with nothing in it is an invisible entry on the wheel.
	const DIR := "res://assets/sprites/UX/icons/"
	for file: String in DirAccess.get_files_at(DIR):
		var tex := load(DIR + file) as AtlasTexture if file.ends_with(".tres") else null
		if tex != null:
			assert_false(tex.get_image().is_invisible(), file)


func _width(l: Label, text: String) -> float:
	return l.get_theme_font(&"font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1,
			l.get_theme_font_size(&"font_size")).x
