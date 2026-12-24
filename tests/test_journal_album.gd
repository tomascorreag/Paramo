extends GutTest

# ===========================================================================
# An animal's page: the player's own polaroid on it, and the album it deals
# ===========================================================================

const JOURNAL_SCENE: PackedScene = preload("res://scenes/ui/field_journal.tscn")
const CONEJO: AnimalData = preload("res://resources/fauna/conejo.tres")

var codex: SpeciesCodex
var journal: FieldJournal
var plate: JournalSpeciesPlate


func before_each() -> void:
	codex = SpeciesCodex.new()
	add_child_autofree(codex)
	journal = JOURNAL_SCENE.instantiate() as FieldJournal
	add_child_autofree(journal)
	await get_tree().process_frame
	plate = journal.get_node("%SpeciesPlateLeft") as JournalSpeciesPlate


func after_each() -> void:
	get_tree().paused = false


## `n` annotated pictures of the conejo, a different photograph each while they last.
func _keep(n: int) -> void:
	for i in n:
		codex.keep_picture(CONEJO.id, {
			"species": CONEJO,
			"photo": CONEJO.trap_photos[(i + 2) % CONEJO.trap_photos.size()],
			"day": i + 1, "time": 0.25, "found": true,
		})
	codex.discover(CONEJO.id)


func _open_page() -> void:
	journal.open()
	journal.show_species(CONEJO.id)


func _deal(n: int) -> void:
	_keep(n)
	_open_page()
	plate._held.clicked.emit()


func _finish(tween: Tween) -> void:
	tween.custom_step(5.0)


func _press(action: StringName) -> bool:
	var e := InputEventAction.new()
	e.action = action
	e.pressed = true
	journal.album._input(e)
	return get_viewport().is_input_handled()


# --- On the page ----------------------------------------------------------------

func test_the_page_shows_the_first_picture_the_player_found() -> void:
	_keep(3)
	_open_page()
	var first: TrapPhotoData = codex.pictures_of(CONEJO.id)[0]["photo"]
	var shown := plate.photo_floats()[0]
	assert_same(shown.texture, first.texture)
	assert_ne(shown.texture, CONEJO.species.field.texture)
	var part: Vector4 = (shown.material as ShaderMaterial).get_shader_parameter(&"region")
	var whole: Vector2 = first.texture.get_size()
	assert_almost_eq(part.z * whole.x, part.w * whole.y, 0.5, "a square of it, not stretched")
	assert_true(Rect2(part.x, part.y, part.z, part.w).encloses(first.subject), "with the animal in it")
	_keep(1)
	journal.show_species(CONEJO.id)
	assert_same(plate.photo_floats()[0].texture, first.texture, "a later one does not replace it")


func test_a_plants_polaroids_do_not_answer() -> void:
	codex.discover(&"frailejon")
	_keep(1)
	journal.open()
	journal.show_species(&"frailejon")
	var species := ObjectRegistry.plant_for(&"frailejon").species
	assert_eq(codex.photos_shown(), [species.sheet, species.field, codex.pictures_of(CONEJO.id)[0]["photo"]]
			as Array[PhotoData], "what the two pages show is what the credits list")
	assert_null(plate._held)
	var right := journal.get_node("%SpeciesPlateRight") as JournalSpeciesPlate
	assert_true(right._held.visible, "the animal's on the facing page does")
	assert_true(right.get_parent().get_parent().get_parent() == right._page())


func test_the_hand_on_the_polaroid_does_not_move_with_it() -> void:
	_keep(3)
	_open_page()
	var held := plate._held
	var rect := held.get_rect()
	var photo := plate.photo_floats()[0]
	assert_true(rect.encloses(Rect2(photo.photo_rect_in_book()).grow(-6.0)))
	assert_false(held._shadow.visible)
	held._set_up(1.0)
	assert_ne(photo.rotation, 0.0)
	assert_true(held._shadow.visible)
	assert_true(held._pairs[1][0].visible, "the third one looks out from behind")
	assert_eq(held.get_rect(), rect, "or a corner leaving the mouse would flicker")
	assert_lt(held._pairs[0][1].get_index(), photo.get_index(), "they are under it")
	assert_lt(held._pairs[1][1].get_index(), held._pairs[0][0].get_index())
	held._set_up(0.0)
	assert_eq(photo.rotation, 0.0)
	assert_eq(photo.scale, Vector2.ONE)
	assert_false(held._pairs[0][0].visible)


func test_a_single_picture_has_nothing_behind_it() -> void:
	_keep(1)
	_open_page()
	plate._held._set_up(1.0)
	assert_false(plate._held._pairs[0][0].visible)


func test_the_page_corner_yields_to_the_polaroid() -> void:
	_keep(1)
	_open_page()
	var corners := journal.get_node("Book/BookArt/PageCorners") as JournalPageCorners
	var rect := plate._held.get_rect()
	for y: int in range(int(rect.position.y), int(rect.end.y)):
		for x: int in range(int(rect.position.x), int(rect.end.x)):
			if corners.corner_for(Vector2(x, y)) >= 0:
				fail_test("a corner lifts at %d, %d" % [x, y])
				return
	pass_test("none does")


# --- The album --------------------------------------------------------------------

func test_a_click_deals_them_all_from_the_page_and_gathers_them_back() -> void:
	_deal(5)
	var album := journal.album
	assert_true(album.is_open())
	assert_false(plate.photo_floats()[0].visible, "it is that polaroid, not a copy")
	assert_eq(album._hand.count(), 5)
	assert_false(album._hand.is_dealt())
	var pile: Vector2 = album._hand.card(0).position
	assert_eq(album._hand.card(4).position, pile, "from one pile")
	assert_gt(album._hand.card(0).z_index, album._hand.card(4).z_index, "the page's own on top")
	_finish(album._hand._deal_tween)
	assert_true(album._hand.is_dealt())
	for i in 5:
		assert_eq((album._hand.card(i).position + Polaroid.CARD * 0.5).round(), album._hand.place(i))
		assert_eq(album._hand.card(i).scale, Vector2.ONE)
	assert_true(_press(&"pause"))
	assert_true(album.is_open(), "on their way back")
	_finish(album._hand._deal_tween)
	assert_false(album.is_open())
	assert_true(plate.photo_floats()[0].visible)
	assert_true(journal.is_open(), "one step back, to the page")


func test_the_pile_lies_where_the_pages_picture_was() -> void:
	_keep(2)
	_open_page()
	var held := plate._held
	held._set_up(1.0)
	var on_page: Vector2 = (held.get_parent() as Control).get_global_transform_with_canvas() \
			* (held._pivot + held._RISE)
	held.clicked.emit()
	var card := journal.album._hand.card(0)
	var on_card: Vector2 = card.get_global_transform_with_canvas() * card.picture_rect().get_center()
	assert_almost_eq(on_card.distance_to(on_page), 0.0, 0.1)
	assert_almost_eq(card.rotation, held._TILT, 0.001)


func test_one_picture_goes_straight_to_the_whole_of_it() -> void:
	_deal(1)
	var album := journal.album
	assert_true(album.is_enlarged())
	_finish(album._big._tween)
	assert_almost_eq(album._big.size, Polaroid.LARGE, Vector2(0.001, 0.001))
	_press(&"pause")
	_finish(album._big._tween)
	assert_false(album.is_open(), "and straight back")
	assert_true(plate.photo_floats()[0].visible)


func test_a_picked_card_shows_its_whole_picture_and_the_keys_turn_to_the_next() -> void:
	_deal(4)
	var album := journal.album
	_press(&"ui_right")
	assert_eq(album._index, 0, "not while they are being dealt")
	_finish(album._hand._deal_tween)
	album._hand.picked.emit(1)
	assert_true(album.is_enlarged())
	_finish(album._big._tween)
	assert_eq(album._hand.modulate.a, 0.0, "the hand makes way")
	assert_same(album._big.photo, codex.pictures_of(CONEJO.id)[1]["photo"])
	_press(&"ui_right")
	assert_same(album._big.photo, codex.pictures_of(CONEJO.id)[2]["photo"])
	_press(&"pause")
	_finish(album._big._tween)
	assert_true(album.is_open(), "one step back, to the hand")
	assert_eq(album._hand.modulate.a, 1.0)


func test_space_is_left_to_the_book_which_takes_the_album_with_it() -> void:
	_deal(3)
	_press(&"toggle_journal")
	assert_true(journal.album.is_open(), "the journal's own key")
	journal.close()
	_finish(journal.album._fade_tween)
	assert_false(journal.album.is_open())
	assert_true(plate.photo_floats()[0].texture != null and not plate._lent)


func test_nothing_on_the_page_answers_from_under_it() -> void:
	_deal(2)
	var corners := journal.get_node("Book/BookArt/PageCorners") as JournalPageCorners
	corners.hover(Vector2(405, 60))
	corners._rehover()
	assert_eq(corners.shown(), -1)


## A run can keep far more pictures than a trap's card holds.
func test_every_card_of_a_big_hand_can_be_pointed_at() -> void:
	for n: int in [2, 12, 60]:
		var fan := PolaroidFan.new(PolaroidFan.Shape.HAND)
		add_child_autofree(fan)
		fan.size = Vector2(384, 216)
		var captures: Array[Dictionary] = []
		for i in n:
			captures.append({"species": CONEJO, "photo": CONEJO.trap_photos[0], "day": 1, "time": 0.0, "found": true})
		fan.fill(captures, Polaroid.date_of, 0, false)
		var screen := Rect2(Vector2.ZERO, fan.size)
		for i in n:
			fan.rest()
			var at := fan.place(i)
			assert_eq(fan.card_at(at), i, "%d of %d" % [i, n])
			fan.point_at(i)
			assert_eq(fan.card_at(at), i, "the answer does not move the question")
			assert_true(Rect2(fan.place(i) - Polaroid.CARD * 0.5, Polaroid.CARD).has_point(at))
			assert_true(screen.encloses(Rect2(fan.place(i) - Polaroid.CARD * 0.5, Polaroid.CARD)),
					"%d of %d is off the screen" % [i, n])
			for k in range(1, n):
				assert_gte(fan.place(k).x, fan.place(k - 1).x, "in order")


func test_a_click_beside_the_big_picture_puts_it_back() -> void:
	_deal(3)
	var album := journal.album
	_finish(album._hand._deal_tween)
	album._hand.picked.emit(1)
	_finish(album._big._tween)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_WHEEL_DOWN
	click.pressed = true
	album._dim.gui_input.emit(click)
	assert_true(album.is_enlarged(), "the wheel is not a click")
	click.button_index = MOUSE_BUTTON_LEFT
	album._dim.gui_input.emit(click)
	_finish(album._big._tween)
	assert_false(album.is_enlarged())
	assert_true(album.is_open(), "one step back, to the hand")
