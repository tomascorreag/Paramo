extends GutTest

# ===========================================================================
# Camera trap — what trips it, what lands on its card, and the viewer
# ===========================================================================

const CONEJO: AnimalSpeciesData = preload("res://resources/fauna/conejo.tres")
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
	rabbit.place_at(TRAP_CELL + Vector2i(CameraTrap.RANGE, -CameraTrap.RANGE))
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
	assert_false(trap.take_picture(AnimalSpeciesData.new()))
	assert_eq(trap.captures.size(), 0)
	assert_false(trap._glow.visible)


# --- The card ---------------------------------------------------------------

func test_new_pictures_show_the_marker_until_seen() -> void:
	assert_false(trap._marker.visible)
	trap.take_picture(CONEJO)
	trap.take_picture(CONEJO)
	assert_eq(trap.unseen_count(), 2)
	assert_true(trap._marker.visible)
	trap.mark_seen(trap.captures[0])
	assert_true(trap._marker.visible, "one is still new")
	trap.mark_seen(trap.captures[1])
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
	var two := AnimalSpeciesData.new()
	var a := TrapPhotoData.new()
	var b := TrapPhotoData.new()
	two.trap_photos = [a, b] as Array[TrapPhotoData]
	for _i in 3:
		trap.take_picture(two)
	assert_eq(trap.captures.map(func(c: Dictionary) -> TrapPhotoData: return c["photo"]), [a, b, a])


## CC BY ships on the condition that the photographer is named.
func test_every_trap_photograph_is_credited_and_lossy() -> void:
	for file: String in DirAccess.get_files_at("res://resources/fauna"):
		if not file.ends_with(".tres"):
			continue
		var data := load("res://resources/fauna/" + file) as AnimalSpeciesData
		if data == null:
			continue  # a baked MotionSheet
		assert_ne(String(data.name_key), "", "%s: the viewer prints its name" % file)
		for p: TrapPhotoData in data.trap_photos:
			assert_not_null(p.texture, file)
			assert_string_contains(p.credit, "CC")
			var import := FileAccess.get_file_as_string(p.texture.resource_path + ".import")
			assert_string_contains(import, "compress/mode=1")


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


func test_view_glyph_is_gold_while_something_is_new() -> void:
	var view := ActionViewCameraTrap.new()
	var ctx := _ctx(TRAP_CELL, TRAP_CELL)
	var plain := view.icon_for(ctx)
	trap.take_picture(CONEJO)
	assert_ne(view.icon_for(ctx), plain)
	trap.mark_seen(trap.captures[0])
	assert_eq(view.icon_for(ctx), plain)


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


func test_the_game_starts_with_the_trap_and_nothing_else_unlocked() -> void:
	var base: Node = (load("res://scenes/templates/gameplay_base.tscn") as PackedScene).instantiate()
	var owned: Array[StringName] = (base.get_node("UnlockState") as UnlockState).starts_unlocked
	base.free()
	assert_eq(owned, [CameraTrap.KIND] as Array[StringName])
	var unlocks := UnlockState.new()
	unlocks.starts_unlocked = owned
	add_child_autofree(unlocks)
	unlocks._unlocked[&"fence"] = true
	unlocks._on_season_started(0, null)
	assert_true(unlocks.is_unlocked(CameraTrap.KIND), "a new run still has it")
	assert_false(unlocks.is_unlocked(&"fence"), "and only it")


func test_placing_the_trap_does_not_finish_the_tutorials_planting_step() -> void:
	var tutorial := TutorialController.new()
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
	assert_false(v._photo.visible)
	_press(v, &"ui_right")
	assert_eq(v._index, -1)


func test_it_opens_on_the_oldest_new_picture_and_pages_through() -> void:
	for _i in 3:
		trap.take_picture(CONEJO)
	trap.mark_seen(trap.captures[0])
	var v := _viewer()
	v.open(trap)
	assert_eq(v._index, 1)
	assert_true(v._new_tag.visible)
	assert_eq(trap.unseen_count(), 1, "showing a picture marks it seen")
	_press(v, &"ui_right")
	assert_eq(trap.unseen_count(), 0)
	_press(v, &"ui_left")
	assert_eq(v._index, 1)
	assert_false(v._new_tag.visible, "seen a moment ago")
	v.close()
	v.open(trap)
	assert_eq(v._index, 2, "nothing new: the latest")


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
		for l: Label in [v._stamp, v._credit]:
			l.text = v.stamp_for(trap.captures[0]) if l == v._stamp else v.credit_for(trap.captures[0])
			assert_lt(_width(l, l.text), CameraTrapViewer.PHOTO_SIZE.x, "%s: %s" % [locale, l.text])
			assert_false("UI_" in l.text or "FAUNA_" in l.text or "{" in l.text, l.text)
		for key: String in ["UI_TRAP_TITLE", "UI_TRAP_EMPTY", "UI_TRAP_NEW"]:
			assert_lt(_width(v._stamp, tr(key)), CameraTrapViewer.PHOTO_SIZE.x - 16.0)


func test_the_panel_fits_a_window_smaller_than_the_monitor() -> void:
	# 1080p window on a 1440p monitor: N = 5, a 384x216 view.
	assert_eq(CameraTrapViewer.fit_scale(Vector2(1920, 1080), 5), 4)
	assert_eq(CameraTrapViewer.fit_scale(Vector2(1920, 1080), 4), 4, "never above the world's")
	assert_eq(CameraTrapViewer.fit_scale(Vector2(200, 100), 2), 1)


func test_a_full_card_of_thumbnails_fits() -> void:
	var w: float = CameraTrap.CARD_SIZE * (CameraTrapViewer.THUMB_SIZE.x + CameraTrapViewer.THUMB_GAP) \
			- CameraTrapViewer.THUMB_GAP
	assert_lte(w, CameraTrapViewer.PHOTO_SIZE.x)


func _width(l: Label, text: String) -> float:
	return l.get_theme_font(&"font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1,
			l.get_theme_font_size(&"font_size")).x
