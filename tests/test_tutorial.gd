extends GutTest

# Guards the FTUE (scripts/ui/tutorial_controller.gd) and the two run-opening
# rules it depends on: the day starts a bit after dawn, and the world lights no
# fires of its own on that first day.
#
# The failure these exist to catch is silent in all three cases. The tutorial
# advances off signals it looks up BY NAME at runtime, so renaming
# `path_dispatched` or `placement_paid` leaves a step that simply never
# completes — no error, just a hint strip that sits there forever. Likewise a
# step key missing from the CSV renders as "TUTORIAL_MOVE" on the panel.

const CSV_PATH: String = "res://assets/translations/paramo.csv"
const BASE_SCENE: String = "res://scenes/templates/gameplay_base.tscn"

# Step id -> (class that emits the completion signal, signal name). Mirrors
# TutorialController._connect_step_signal; if that match block changes, this
# table has to change with it, which is the point.
const STEP_SIGNALS: Dictionary = {
	&"move": ["res://scripts/systems/interaction/click_to_move_controller.gd", "path_dispatched"],
	&"discover": ["res://scripts/systems/ecology/species_codex.gd", "discovered"],
	&"journal": ["res://scripts/ui/field_journal.gd", "opened"],
	&"bitacora": ["res://scripts/ui/field_journal.gd", "spread_changed"],
	&"shop": ["res://scripts/systems/economy/unlock_state.gd", "unlock_changed"],
	&"close_journal": ["res://scripts/ui/field_journal.gd", "closed"],
	&"build": ["res://scripts/systems/economy/unlock_state.gd", "placement_paid"],
	&"discover_more": ["res://scripts/systems/ecology/species_codex.gd", "discovered"],
	&"shop_ladder": ["res://scripts/systems/economy/unlock_state.gd", "unlock_changed"],
	&"close_journal_ladder": ["res://scripts/ui/field_journal.gd", "closed"],
	&"build_ladder": ["res://scripts/systems/economy/unlock_state.gd", "placement_paid"],
	&"build_endpoint": ["res://scripts/systems/economy/unlock_state.gd", "placement_paid"],
	&"fire_douse": ["res://scripts/systems/ecology/fire_manager.gd", "tile_extinguished"],
}

## Steps that advance on something other than a named signal, and what instead.
## Kept as an explicit list rather than "everything not in STEP_SIGNALS" so that
## a step losing its signal entry fails here instead of being quietly reclassified.
const UNSIGNALLED_STEPS: Dictionary = {
	&"welcome": "narrative dwell",
	&"charge": "narrative dwell",
	&"fire_follow": "polled: the fire's cell entering the frame",
	&"closing": "narrative dwell",
}

# The build steps also hang off the placement controller: `build` leaves early
# when a traversal OPENS its second click, and `build_endpoint` rewinds when that
# placement closes without building. Same silent-failure risk as the table above.
const PLACEMENT_SIGNALS: Array[String] = ["placement_began", "placement_ended"]
const PLACEMENT_SCRIPT: String = "res://scripts/systems/interaction/traversal_placement_controller.gd"

var _csv_keys: Dictionary = {}


# The SHIPPED defaults, off a fresh instance of the script — not off the live
# SeasonManager autoload. Other suites (test_season_manager) write the autoload's
# exports and don't restore them, so reading it here makes this pass or fail on
# test order.
func _season_defaults() -> Node:
	var script: GDScript = load("res://scripts/systems/run/season_manager.gd")
	return autofree(script.new())


func before_all() -> void:
	var f := FileAccess.open(CSV_PATH, FileAccess.READ)
	assert_not_null(f, "%s must exist" % CSV_PATH)
	if f == null:
		return
	f.get_csv_line() # header
	while not f.eof_reached():
		var row := f.get_csv_line()
		if row.size() >= 3 and not row[0].is_empty():
			_csv_keys[row[0]] = row
	f.close()


# --- The step table ---------------------------------------------------------

func test_steps_teach_move_journal_shop_build_in_order() -> void:
	var ids: Array = []
	for step: Dictionary in TutorialController._STEPS:
		if not bool(step.get("narrative", false)):
			ids.append(step["id"])
	assert_eq(ids, [&"move", &"discover", &"journal", &"bitacora", &"shop",
			&"close_journal", &"build", &"discover_more", &"shop_ladder",
			&"close_journal_ladder", &"build_ladder", &"build_endpoint",
			&"fire_follow", &"fire_douse"],
			"FTUE order is load-bearing: the bitácora tab exists only once "
			+ "something is identified, the frailejón is only on sale once it is, "
			+ "the shop step can only be done from the journal the steps before "
			+ "it opened, the build step only with the plant the shop step sold, "
			+ "from a world the close step got back to — and the fire arc runs "
			+ "last because it is the only part that needs the player already "
			+ "able to walk away.")


func test_the_step_kinds_name_real_wiring() -> void:
	# A "kind" reuses another step's completion wiring. One that names wiring
	# _connect_step_signal has no branch for connects nothing, and the strip
	# hangs on it — the FTUE's signature silent failure.
	const WIRED: Array[StringName] = [&"move", &"discover", &"journal", &"bitacora",
			&"shop", &"close_journal", &"build", &"build_endpoint", &"fire_douse"]
	for step: Dictionary in TutorialController._STEPS:
		if step.has("kind"):
			assert_true(WIRED.has(step["kind"]),
					"step '%s' has kind '%s', which nothing wires" % [step["id"], step["kind"]])


func test_the_shop_sells_only_the_path_the_tokens_were_priced_for() -> void:
	# The opening balance is exactly a frailejón and a ladder. Anything else
	# bought on the way through leaves the ladder step unfinishable on day one.
	var ctl: TutorialController = autofree(TutorialController.new())
	var espeletia: Array[StringName] = []
	for kind: StringName in ObjectRegistry.kinds():
		if ObjectRegistry.is_espeletia(kind):
			espeletia.append(kind)
	assert_eq(espeletia.size(), 3, "three frailejones are registered")
	for i: int in TutorialController._STEPS.size():
		ctl._step = i
		var id: StringName = TutorialController._STEPS[i]["id"]
		var sells: Array[StringName] = ctl._granted_purchases()
		var before_shop: bool = i < _index_of(&"shop")
		var ladder_step: Dictionary = TutorialController._STEPS[_index_of(&"shop_ladder")]
		var ladder_on_sale: bool = i >= _index_of(&"shop_ladder") \
				and not TutorialController._is_disabled(ladder_step)
		assert_eq(sells.has(&"frailejon"), not before_shop, "frailejón on sale at '%s'" % id)
		assert_eq(sells.has(&"ladder"), ladder_on_sale, "ladder on sale at '%s'" % id)
		for other: StringName in [&"bridge", &"fence", &"hypericum", &"arcytophyllum"]:
			assert_false(sells.has(other), "'%s' must not be on sale at '%s'" % [other, id])
	TutorialGate.restrict_purchases([&"ladder"])
	assert_true(TutorialGate.allows_purchase(&"ladder"))
	assert_false(TutorialGate.allows_purchase(&"fence"))
	TutorialGate.release()
	assert_true(TutorialGate.allows_purchase(&"fence"), "release lifts the shop limit")


func test_a_disabled_step_is_stepped_over() -> void:
	var ctl: TutorialController = autofree(TutorialController.new())
	for i: int in TutorialController._STEPS.size():
		if TutorialController._is_disabled(TutorialController._STEPS[i]):
			ctl._step = i
			assert_false(ctl._step_applies(),
					"disabled step '%s' must not show" % TutorialController._STEPS[i]["id"])


func test_the_first_find_is_a_frailejon_and_the_second_is_anything() -> void:
	for step: Dictionary in TutorialController._STEPS:
		match step["id"]:
			&"discover":
				assert_eq(step.get("finds", &""), TutorialController._FRAILEJON)
				assert_eq(step.get("grants", -1), TutorialGate.Action.INSPECT,
						"the first right click the game accepts is the magnifier")
			&"discover_more":
				assert_false(step.has("finds"), "any new species counts, grasses included")
				assert_false(step.has("grants"))


func test_opening_balance_covers_a_frailejon_and_then_a_ladder() -> void:
	# The FTUE buys and plants a frailejón, then buys and builds a ladder, all on
	# day one — and visitor income only arrives at day end.
	var unlocks := UnlockState.new()
	autofree(unlocks)
	var due: float = unlocks.unlock_cost_for(&"frailejon") + unlocks.placement_cost_per_tile \
			+ unlocks.unlock_cost_for(&"ladder") \
			+ unlocks.placement_cost_per_tile * Ladder.OCCUPIED_CELLS
	assert_gte(float(_season_defaults().starting_tokens), due,
			"starting_tokens must cover the whole FTUE shopping list")


func _index_of(id: StringName) -> int:
	for i: int in TutorialController._STEPS.size():
		if TutorialController._STEPS[i]["id"] == id:
			return i
	return -1


func test_the_fire_arc_is_follow_then_douse() -> void:
	# The fire has to be found before it can be put out, or the aura teaches nothing.
	var ids: Array = []
	for step: Dictionary in TutorialController._STEPS:
		ids.append(step["id"])
	var follow: int = ids.find(&"fire_follow")
	assert_eq(ids[follow - 1], &"build_endpoint", "after every taught verb")
	assert_eq(ids[follow + 1], &"fire_douse")
	assert_eq(ids[follow + 2], &"closing", "the sign-off closes the fire arc too")


func test_the_fire_comes_after_the_last_thing_taught() -> void:
	var ctl: TutorialController = autofree(TutorialController.new())
	var codex := autofree(SpeciesCodex.new()) as SpeciesCodex
	ctl._codex = codex
	codex.discover(&"frailejon")
	ctl._step = _index_of(&"build")
	assert_false(ctl._fire_is_next(), "a second species is still to be found")
	ctl._step = _index_of(&"discover_more")
	assert_true(ctl._fire_is_next(), "nothing comes between the find and the fire")
	codex.discover(&"hypericum")
	ctl._step = _index_of(&"build")
	assert_true(ctl._fire_is_next(), "with it found already, planting is the last thing taught")
	ctl._step = _index_of(&"fire_follow")
	assert_false(ctl._fire_is_next(), "one fire, not a second on the way to the first")


func test_the_scripted_fire_stays_inside_the_auras_reach() -> void:
	# The screen-edge aura is the ONLY thing that reports this fire — it is lit
	# off-screen on purpose. FireAuraOverlay contributes nothing past REACH, so a
	# fire placed beyond it leaves the player with a line telling them to follow
	# a glow that is not being drawn.
	assert_lt(TutorialFire.MAX_OFFSCREEN, FireAuraOverlay.REACH,
			"the fire must be lit inside the aura's reach, or nothing points at it")
	assert_lt(TutorialFire.MIN_OFFSCREEN,
			TutorialFire.MAX_OFFSCREEN, "the band must not be empty")
	# And genuinely off screen: the aura's rise term is still fading a fire in
	# at the edge, so a cell scored just outside would be visible AND unlit.
	assert_gt(TutorialFire.MIN_OFFSCREEN, 0.0,
			"a fire the player can already see is not an off-screen fire")


func test_the_strip_docks_clear_of_the_page_being_read() -> void:
	# The pages, MEASURED 2026-09-14 with the book open: left x 60..217 / right
	# 264..420 at 480x270 (1080p fullscreen); left 0..157 / right 204..360 at
	# 360x202 (1440x810 windowed). On resources the strip must clear the RIGHT
	# page (the shop); on the bitácora the LEFT page (the species plate).
	var half: float = TutorialStrip._STRIP_WIDTH * 0.5
	for case: Array in [
			[480.0, Rect2(60, 21, 157, 231), Rect2(264, 21, 156, 231)],
			[360.0, Rect2(0, -13, 157, 231), Rect2(204, -13, 156, 231)]]:
		var view_w: float = case[0]
		var left: Rect2 = case[1]
		var right: Rect2 = case[2]
		var shop_c: float = TutorialStrip.dock_center(view_w, false, left, right)
		assert_lte(shop_c + half, right.position.x, "%d wide: strip covers the shop" % view_w)
		assert_gte(shop_c - half, 0.0, "%d wide: strip off the left edge" % view_w)
		var read_c: float = TutorialStrip.dock_center(view_w, true, left, right)
		assert_gte(read_c - half, left.end.x, "%d wide: strip covers the plate" % view_w)
		assert_lte(read_c + half, view_w, "%d wide: strip off the right edge" % view_w)
	assert_eq(TutorialStrip.dock_center(480.0, false, Rect2(), Rect2()), 240.0,
			"no page rect, no dock")


func test_the_open_book_points_at_what_the_step_asks_for() -> void:
	var frailejon: Array[StringName] = [&"frailejon"]
	var none: Array[StringName] = []
	var c := TutorialController._cue_for(&"bitacora", &"run", none)
	assert_true(c["tab"], "the bitácora step points at the tab from resources")
	c = TutorialController._cue_for(&"bitacora", &"bitacora", none)
	assert_false(c["tab"], "and stops once the book is there")
	c = TutorialController._cue_for(&"shop", &"bitacora", frailejon)
	assert_true(c["tab"], "a shop step on the bitácora points back at resources")
	assert_true((c["entries"] as Array).is_empty())
	c = TutorialController._cue_for(&"shop", &"run", frailejon)
	assert_false(c["tab"])
	assert_eq(c["entries"], frailejon, "and at what it sells once the shop shows")
	c = TutorialController._cue_for(&"close_journal", &"run", frailejon)
	assert_false(c["tab"])
	assert_true((c["entries"] as Array).is_empty(), "other steps point at nothing")


func test_no_caption_floor_without_a_running_strip() -> void:
	var ctl: TutorialController = autofree(TutorialController.new())
	assert_eq(ctl.caption_floor(), 0.0)
	assert_lt(TutorialPointer.PULSE_MAX, 0.5,
			"the frailejón pulse is a hint toward white, not a white flash")


# --- Pointing at what to do -----------------------------------------------------

func test_every_step_that_asks_for_something_shows_where() -> void:
	# The four that point at nothing here are shown by something else.
	const ELSEWHERE: Dictionary = {
		&"bitacora": "the tab bobs (_cue_for)",
		&"shop": "the tab and the swatch bob (_cue_for)",
		&"shop_ladder": "the tab and the swatch bob (_cue_for)",
		&"build_endpoint": "the placement's own x marks",
		&"fire_follow": "the glow at the edge of the screen",
	}
	for step: Dictionary in TutorialController._STEPS:
		var target := TutorialController._pointer_for(step, true, &"frailejon")
		var silent: bool = bool(step.get("narrative", false)) \
				or ELSEWHERE.has(step["id"])
		assert_eq(target == &"", silent, "step '%s' points at '%s'" % [step["id"], target])


func test_what_a_step_points_at_follows_the_book_and_the_purchase() -> void:
	var shop: Dictionary = TutorialController._STEPS[_index_of(&"shop")]
	assert_eq(TutorialController._pointer_for(shop, false, &""), TutorialPointer.JOURNAL_BUTTON,
			"with the book shut, the way in")
	var build: Dictionary = TutorialController._STEPS[_index_of(&"build")]
	assert_eq(TutorialController._pointer_for(build, false, &"ladder"), &"",
			"a ladder starts at the foot of a ledge, not on any open ground")
	assert_eq(TutorialController._pointer_for(
			TutorialController._STEPS[_index_of(&"discover")], false, &""), TutorialPointer.FRAILEJON)
	assert_eq(TutorialController._pointer_for(
			TutorialController._STEPS[_index_of(&"discover_more")], false, &""), TutorialPointer.NEW_PLANT)


func test_the_journal_button_bobs_and_comes_back() -> void:
	var hud := (load("res://scenes/ui/hud.tscn") as PackedScene).instantiate() as HUD
	add_child_autofree(hud)
	var icon := (hud.get_node(^"%JournalButton") as Button).get_child(0) as Control
	var pointer := TutorialPointer.new()
	pointer.hud = hud
	var seen: Dictionary = {}
	for i: int in 40:
		pointer.point_at(TutorialPointer.JOURNAL_BUTTON, Pathfinder.NO_CELL, Rect2(), 0.05)
		seen[icon.position.y] = true
	assert_gt(seen.size(), 2, "the icon moves")
	pointer.point_at(&"", Pathfinder.NO_CELL, Rect2(), 0.05)
	assert_eq(icon.position.y, 0.0, "and is put back when the step is done")


# --- Clicking the card ------------------------------------------------------------

# A tutorial with its first line up, in a run that is on.
func _live_tutorial() -> TutorialController:
	var phase_before: int = SeasonManager.phase
	SeasonManager.phase = SeasonManager.Phase.ACTIVE
	var ctl := TutorialController.new()
	add_child_autofree(ctl)
	ctl.set_process(false)
	ctl._process(0.0)
	SeasonManager.phase = phase_before
	return ctl


func _click_card(ctl: TutorialController) -> void:
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	ctl._strip._panel.gui_input.emit(click)


func _pass_time(ctl: TutorialController, seconds: float) -> void:
	for i: int in roundi(seconds / 0.05):
		ctl._process(0.05)


func test_the_first_click_finishes_the_typing_and_the_second_moves_on() -> void:
	var ctl := _live_tutorial()
	assert_eq(ctl._current_id(), &"welcome")
	_pass_time(ctl, 0.5)
	assert_between(ctl._strip._label.visible_characters, 20, 40, "part of the way in")
	_click_card(ctl)
	assert_eq(ctl._strip._rested_at, Vector2.INF, "a click counts as being there")
	assert_false(ctl._strip.is_typing(), "all of it at once")
	_pass_time(ctl, 0.4)
	assert_eq(ctl._current_id(), &"welcome", "and it stays to be read")
	_click_card(ctl)
	_pass_time(ctl, 0.4)
	assert_eq(ctl._current_id(), &"charge", "under half a second from the click to the next line")
	assert_true(ctl._strip.is_typing(), "which types in from its start")
	TutorialGate.release()


func test_a_key_or_a_click_on_the_ground_does_the_same_for_a_story_line() -> void:
	var ctl := _live_tutorial()
	_pass_time(ctl, 0.5)
	var key := InputEventKey.new()
	key.keycode = KEY_E
	key.pressed = true
	ctl._unhandled_input(key)
	assert_false(ctl._strip.is_typing())
	assert_false(ctl._advancing)
	ctl._unhandled_input(key)
	assert_true(ctl._advancing)
	TutorialGate.release()


func test_a_line_types_in_without_moving_the_panel() -> void:
	var ctl := _live_tutorial()
	await wait_process_frames(2)
	var strip := ctl._strip
	assert_true(strip.is_typing())
	assert_eq(strip._next_glyph.modulate.a, 0.0, "nothing to move on from yet")
	var rect := strip.panel_rect()
	var length: int = tr(strip._label.text).length()
	for i: int in ceili(length / TutorialStrip.TYPE_SPEED / 0.05):
		assert_true(strip.is_typing())
		strip.tick_typing(0.05)
	await wait_process_frames(2)
	assert_false(strip.is_typing(), "the whole line, at the speed it says")
	assert_eq(strip._next_glyph.modulate.a, 1.0)
	assert_eq(strip.panel_rect(), rect)
	TutorialGate.release()


func test_typing_is_never_what_a_reader_waits_for() -> void:
	assert_lt(1.0 / TutorialStrip.TYPE_SPEED, TutorialController._DWELL_PER_CHAR * 0.5,
			"an unclicked story line is up long after it is typed")


func test_a_task_done_mid_typing_shows_the_rest_of_its_line() -> void:
	var ctl := _live_tutorial()
	ctl._show_step(_index_of(&"discover"))
	_pass_time(ctl, 0.2)
	assert_true(ctl._strip.is_typing())
	ctl._complete_step()
	assert_false(ctl._strip.is_typing())
	TutorialGate.release()


func test_a_click_on_the_card_of_a_task_does_not_skip_the_task() -> void:
	var ctl := _live_tutorial()
	ctl._show_step(_index_of(&"discover"))
	_pass_time(ctl, 0.2)
	_click_card(ctl)
	assert_false(ctl._strip.is_typing(), "the first click finishes its line")
	assert_eq(ctl._pointer._nudge, 0.0)
	_click_card(ctl)
	assert_gt(ctl._pointer._nudge, 0.0, "the next makes the mark beat harder instead")
	_pass_time(ctl, 2.0)
	assert_eq(ctl._current_id(), &"discover",
			"with nothing identified the shop has nothing to sell")
	TutorialGate.release()


func test_the_next_line_waits_for_the_book_a_find_is_raising() -> void:
	var ctl := _live_tutorial()
	var journal := autofree(FieldJournal.new()) as FieldJournal
	ctl._journal = journal
	ctl._show_step(_index_of(&"discover"))
	_pass_time(ctl, 1.5)
	journal._presenting = 1
	ctl._complete_step()
	_pass_time(ctl, 1.0)
	assert_eq(ctl._current_id(), &"discover", "the shop line is about a book that isn't there yet")
	journal._presenting = 0
	_pass_time(ctl, 0.1)
	assert_ne(ctl._current_id(), &"discover", "a book that never came doesn't hang the strip")
	TutorialGate.release()


func test_the_skip_button_shows_only_around_the_strip() -> void:
	var ctl := _live_tutorial()
	await wait_process_frames(2)
	var strip := ctl._strip
	assert_eq(strip._skip_button.modulate.a, 0.0, "nothing under the card when it comes up")
	assert_eq(strip._skip_button.mouse_filter, Control.MOUSE_FILTER_IGNORE,
			"and nothing hidden to press")
	# The click that picked the language leaves the pointer where the card comes up.
	strip._seen_pointer = false
	strip._pointer_at = func() -> Vector2: return strip.panel_rect().get_center()
	for i: int in 10:
		strip.tick_skip_reveal(0.05)
	assert_eq(strip._skip_button.modulate.a, 0.0, "a pointer that was already there is not a hover")
	strip._pointer_at = func() -> Vector2: return strip.panel_rect().get_center() + Vector2.ONE
	for i: int in 10:
		strip.tick_skip_reveal(0.05)
	assert_eq(strip._skip_button.modulate.a, 1.0, "the pointer on the card brings it up")
	assert_eq(strip._skip_button.mouse_filter, Control.MOUSE_FILTER_STOP)
	strip._pointer_at = func() -> Vector2: return Vector2(-500, -500)
	strip.tick_skip_reveal(0.05)
	assert_eq(strip._skip_button.modulate.a, 1.0, "it stays long enough to reach")
	for i: int in 60:
		strip.tick_skip_reveal(0.05)
	assert_eq(strip._skip_button.modulate.a, 0.0, "and goes")
	TutorialGate.release()


# There is no mountain in these tests to light a real one on.
class FakeFire extends TutorialFire:
	var takes: bool = true

	func light(_with: Pathfinder, _for: Player) -> void:
		if takes:
			cell = Vector2i.ZERO


func test_the_fire_waits_for_the_book_to_come_up_and_go_down() -> void:
	var ctl := _live_tutorial()
	ctl._fire = FakeFire.new()
	var journal := autofree(FieldJournal.new()) as FieldJournal
	ctl._journal = journal
	ctl._show_step(_index_of(&"discover_more"))
	_pass_time(ctl, 1.5)
	journal._presenting = 1
	ctl._complete_step()
	_pass_time(ctl, 1.0)
	assert_eq(ctl._current_id(), &"discover_more", "the find's page is on its way up")
	assert_false(ctl._fire.is_lit(), "and nothing burns during the find's flash")
	assert_eq(ctl._strip._panel.mouse_filter, Control.MOUSE_FILTER_IGNORE,
			"an invisible panel would eat clicks on the page under it")
	assert_eq(ctl.caption_floor(), 0.0, "and push captions up for nothing")
	journal._presenting = 0
	journal._open = true
	_pass_time(ctl, 1.0)
	assert_false(ctl._fire.is_lit(), "nor behind the open page")
	journal._open = false
	get_tree().paused = true
	ctl._process(0.05)
	get_tree().paused = false
	assert_false(ctl._fire.is_lit(), "nor while the book is dropping")
	ctl._process(0.05)
	assert_true(ctl._fire.is_lit())
	assert_eq(ctl._current_id(), &"discover_more", "the glow is up before the line about it")
	_pass_time(ctl, TutorialController._GLOW_LEAD + 0.05)
	assert_eq(ctl._current_id(), &"fire_follow")
	assert_eq(ctl._strip._panel.mouse_filter, Control.MOUSE_FILTER_STOP)
	TutorialGate.release()


func test_with_nowhere_to_light_a_fire_the_tutorial_goes_on_without_it() -> void:
	var ctl := _live_tutorial()
	var fire := FakeFire.new()
	fire.takes = false
	ctl._fire = fire
	ctl._show_step(_index_of(&"discover_more"))
	_pass_time(ctl, 1.5)
	ctl._complete_step()
	_pass_time(ctl, 0.5)
	assert_eq(ctl._current_id(), &"closing")
	TutorialGate.release()


func _fire_candidate(cell: Vector2i, cost: float, cheb: int, sd: float) -> Dictionary:
	return {"cell": cell, "cost": cost, "cheb": cheb, "sd": sd}


func test_the_fire_is_the_shortest_walk_off_screen() -> void:
	# Two off-screen fires in the band: the nearer walk wins, even though the
	# other sits deeper in the aura.
	var picked := TutorialFire.rank([
		_fire_candidate(Vector2i(20, 0), 16.0, 16, 0.40),
		_fire_candidate(Vector2i(8, 0), 8.0, 8, 0.12),
	])
	assert_eq(picked, Vector2i(8, 0))


func test_the_fire_is_never_across_a_river() -> void:
	# Six cells away as the crow flies, but the walk goes round by a bridge: 24
	# steps. It is off screen and reachable, and still must lose to a longer
	# straight walk on the player's own bank.
	var picked := TutorialFire.rank([
		_fire_candidate(Vector2i(6, 0), 24.0, 6, 0.15),
		_fire_candidate(Vector2i(0, 11), 11.0, 11, 0.30),
	])
	assert_eq(picked, Vector2i(0, 11))
	assert_eq(TutorialFire.rank([
		_fire_candidate(Vector2i(6, 0), 24.0, 6, 0.15),
	]), Pathfinder.NO_CELL, "a detour alone is no fire at all")


func test_an_empty_band_falls_back_to_the_nearest_walk_not_the_farthest() -> void:
	var picked := TutorialFire.rank([
		_fire_candidate(Vector2i(5, 0), 5.0, 5, -0.2),
		_fire_candidate(Vector2i(14, 0), 14.0, 14, -0.05),
	])
	assert_eq(picked, Vector2i(5, 0))
	assert_eq(TutorialFire.rank([]), Pathfinder.NO_CELL)


func test_the_scripted_fire_outlasts_the_walk() -> void:
	# The other concession, that it never spreads, is test_fire_manager's
	# test_a_contained_fire_never_spreads.
	#
	# Fuel: a default tile burns out in roughly fuel_default / fuel_burn_per_second
	# seconds at full intensity. The player has to notice the glow, read the
	# line and cross most of a screen; a fire that dies on the way leaves the
	# strip asking for a click on nothing.
	var default_life: float = FireManager.profile.fuel_default \
			/ FireManager.profile.fuel_burn_per_second
	var tutorial_life: float = TutorialFire.FUEL / FireManager.profile.fuel_burn_per_second
	assert_gt(tutorial_life, default_life * 4.0,
			"the tutorial fire must outlast the walk over to it by a wide "
			+ "margin — %.0fs is what a normal tile gets" % default_life)


func test_narrative_brackets_the_instructions() -> void:
	# Prose between two things the player is being asked to do reads as an
	# interruption; prose before the first and after the last reads as a frame.
	# Also guards the thing that would break silently: a narrative step has no
	# entry in _connect_step_signal, so one landing in the middle of the taught
	# sequence would still advance, but on a timer, mid-lesson.
	var flags: Array = []
	for step: Dictionary in TutorialController._STEPS:
		flags.append(bool(step.get("narrative", false)))
	var first_instruction: int = flags.find(false)
	var last_instruction: int = flags.rfind(false)
	assert_gt(first_instruction, 0, "the FTUE must open with narrative")
	assert_lt(last_instruction, flags.size() - 1, "the FTUE must close with narrative")
	for i: int in range(first_instruction, last_instruction + 1):
		assert_false(flags[i],
				"step %d is narrative but sits between two instruction steps"
				% i)


func test_narrative_steps_have_no_completion_signal() -> void:
	# The inverse of STEP_SIGNALS: narrative advances on a dwell timer, so a
	# narrative id appearing in the signal table means one of the two is wrong.
	for step: Dictionary in TutorialController._STEPS:
		if bool(step.get("narrative", false)):
			assert_false(STEP_SIGNALS.has(step["id"]),
					"narrative step '%s' must not claim a completion signal"
					% step["id"])


func test_one_walk_is_enough() -> void:
	# The next step has the player walk to a plant anyway.
	for step: Dictionary in TutorialController._STEPS:
		if step["id"] == &"move":
			assert_eq(int(step.get("repeat", 1)), 1)


func test_no_line_can_flicker_past() -> void:
	# Several steps can be satisfied by an action already in flight — a click
	# landing mid-fade, a key held over from the step before. The floor is what
	# stops a line appearing and vanishing inside a few frames.
	assert_gte(TutorialController._MIN_ON_SCREEN, 0.75,
			"below this a line can be gone before it is read")
	assert_lte(TutorialController._MIN_ON_SCREEN, 1.5,
			"and above this the strip lags behind a player who has already done it")


func test_the_hover_reticle_is_hidden_until_walking_is_taught() -> void:
	# The in-world cursor says "this cell is a destination". Before the FTUE
	# grants MOVE it isn't one, so the reticle must not be drawn — the same
	# reason the click itself is refused.
	var src := FileAccess.get_file_as_string("res://scripts/systems/interaction/ux_overlay.gd")
	assert_false(src.is_empty(), "ux_overlay.gd must be readable")
	assert_true(src.contains("TutorialGate.allows(TutorialGate.Action.MOVE)"),
			"UXOverlay must stop tracking the hovered cell while the FTUE "
			+ "withholds MOVE")


func test_skip_needs_a_deliberate_hold() -> void:
	# The FTUE's skip is irreversible and its button sits over the middle of the
	# screen for the whole tutorial. A click-length press must not reach the
	# threshold; the hold has to be long enough to be a decision.
	assert_gte(TutorialStrip._SKIP_HOLD, 0.75,
			"a hold shorter than this is an accidental skip waiting to happen")
	assert_lte(TutorialStrip._SKIP_HOLD, 2.0,
			"a hold longer than this reads as a broken button")
	assert_gt(TutorialStrip._SKIP_DECAY, 1.0,
			"releasing must drain the bar faster than holding fills it, or a "
			+ "series of stabs at the button accumulates into a skip")


# --- The gate ---------------------------------------------------------------
#
# TutorialGate is a STATIC, so it outlives any one scene and any one test. Every
# test here restores it, and the default it restores to is "everything allowed" —
# a leaked restriction would show up as unrelated suites losing the ability to
# click, buy or build.

func test_the_gate_is_open_by_default() -> void:
	# A run with the FTUE disabled, the balance simulator and every test that
	# never instantiates the controller all go through here.
	for action: int in TutorialGate.Action.values():
		assert_true(TutorialGate.allows(action),
				"action %d must be allowed when nothing has restricted the gate"
				% action)


func test_each_verb_is_blocked_until_the_step_that_teaches_it() -> void:
	# Walks the step list the way a player does, asserting the mask at each one.
	# The property is "cumulative and in step order": a verb is refused before
	# its step, allowed from it, and never taken away again.
	var expected: Dictionary = {
		&"welcome": [],
		&"charge": [],
		&"move": [TutorialGate.Action.MOVE],
		&"discover": [TutorialGate.Action.MOVE, TutorialGate.Action.INSPECT],
		&"journal": [TutorialGate.Action.MOVE, TutorialGate.Action.INSPECT,
				TutorialGate.Action.JOURNAL],
		&"bitacora": [TutorialGate.Action.MOVE, TutorialGate.Action.INSPECT,
				TutorialGate.Action.JOURNAL],
		&"shop": [TutorialGate.Action.MOVE, TutorialGate.Action.INSPECT,
				TutorialGate.Action.JOURNAL, TutorialGate.Action.SHOP],
		&"close_journal": [TutorialGate.Action.MOVE, TutorialGate.Action.INSPECT,
				TutorialGate.Action.JOURNAL, TutorialGate.Action.SHOP],
		&"build": TutorialGate.Action.values(),
		&"discover_more": TutorialGate.Action.values(),
		&"shop_ladder": TutorialGate.Action.values(),
		&"close_journal_ladder": TutorialGate.Action.values(),
		&"build_ladder": TutorialGate.Action.values(),
		&"build_endpoint": TutorialGate.Action.values(),
		# The fire arc teaches an action the gate has no bit for: dousing goes
		# through the tile action menu, which BUILD already opened two steps
		# earlier. Nothing to withhold, so nothing here narrows.
		&"fire_follow": TutorialGate.Action.values(),
		&"fire_douse": TutorialGate.Action.values(),
		&"closing": TutorialGate.Action.values(),
	}
	var seen: int = 0
	var ctl: TutorialController = autofree(TutorialController.new())
	for i: int in TutorialController._STEPS.size():
		var id: StringName = TutorialController._STEPS[i]["id"]
		assert_true(expected.has(id), "step '%s' has no expected mask here" % id)
		if not expected.has(id):
			continue
		seen += 1
		var mask: int = 0
		for action: int in expected[id]:
			mask |= TutorialGate.bit(action)
		ctl._step = i
		TutorialGate.restrict_to(ctl._granted_mask())
		for action: int in TutorialGate.Action.values():
			assert_eq(TutorialGate.allows(action), (mask & TutorialGate.bit(action)) != 0,
					"at step '%s', action %d is on the wrong side of the gate"
					% [id, action])
	assert_eq(seen, TutorialController._STEPS.size())
	TutorialGate.release()


# The one above asks the controller what it grants; this one plays the opening and
# asks the gate, so a step that forgets to apply its mask fails too.
func test_a_running_tutorial_shuts_the_gate_and_opens_it_step_by_step() -> void:
	var phase_before: int = SeasonManager.phase
	SeasonManager.phase = SeasonManager.Phase.ACTIVE
	var ctl := TutorialController.new()
	add_child_autofree(ctl)
	ctl._process(0.0)
	SeasonManager.phase = phase_before
	assert_true(ctl._running, "precondition: the first line is up")
	for action: int in TutorialGate.Action.values():
		assert_false(TutorialGate.allows(action), "nothing is taught yet, action %d" % action)

	ctl._show_step(_index_of(&"move"))
	assert_true(TutorialGate.allows(TutorialGate.Action.MOVE), "the walk line lets the player walk")
	assert_false(TutorialGate.allows(TutorialGate.Action.INSPECT), "and nothing further on")

	ctl._show_step(_index_of(&"build"))
	for action: int in TutorialGate.Action.values():
		assert_true(TutorialGate.allows(action), "every verb by the building step, action %d" % action)
	TutorialGate.release()


func test_every_taught_verb_is_actually_gated_somewhere() -> void:
	# A verb the FTUE grants but nothing checks is a gate that does nothing. The
	# check is textual because the call sites are spread across four scripts and
	# two of them are input handlers there is no cheap way to drive here.
	const CALL_SITES: Dictionary = {
		TutorialGate.Action.MOVE: "res://scripts/systems/interaction/click_to_move_controller.gd",
		TutorialGate.Action.JOURNAL: "res://scripts/ui/field_journal.gd",
		TutorialGate.Action.SHOP: "res://scripts/ui/journal_shop_input.gd",
		TutorialGate.Action.BUILD: "res://scripts/systems/interaction/tile_interaction_controller.gd",
		TutorialGate.Action.INSPECT: "res://scripts/systems/interaction/tile_interaction_controller.gd",
	}
	for step: Dictionary in TutorialController._STEPS:
		if not step.has("grants"):
			continue
		var action: int = step["grants"]
		assert_true(CALL_SITES.has(action),
				"step '%s' grants an action with no known call site" % step["id"])
		if not CALL_SITES.has(action):
			continue
		var path: String = CALL_SITES[action]
		var src := FileAccess.get_file_as_string(path)
		assert_false(src.is_empty(), "%s must be readable" % path)
		var needle := "TutorialGate.allows(TutorialGate.Action.%s)" \
				% TutorialGate.Action.keys()[action]
		assert_true(src.contains(needle),
				"%s must refuse the action while the FTUE withholds it (%s)"
				% [path.get_file(), needle])


func test_tutorial_sees_the_click_before_click_to_move_eats_it() -> void:
	# A click ends a narrative line early, via _unhandled_input — which
	# propagates BOTTOM-UP and stops at the first node that consumes.
	# ClickToMoveController consumes it (set_input_as_handled), so the Tutorial
	# node has to come after it in the scene for the click to reach the FTUE at
	# all. Reordering them costs click-to-advance, silently: the line still
	# advances, but only when its dwell runs out.
	var state := (load(BASE_SCENE) as PackedScene).get_state()
	var tutorial: int = -1
	var click_to_move: int = -1
	for i: int in state.get_node_count():
		match state.get_node_name(i):
			"Tutorial":
				tutorial = i
			"ClickToMoveController":
				click_to_move = i
	assert_gt(tutorial, -1, "gameplay_base must carry a Tutorial node")
	assert_gt(click_to_move, -1, "gameplay_base must carry a ClickToMoveController")
	assert_gt(tutorial, click_to_move,
			"Tutorial must sit after ClickToMoveController, or the click that "
			+ "skips a narrative line is consumed before the FTUE sees it")


func test_every_step_signal_still_exists() -> void:
	for id: StringName in STEP_SIGNALS:
		var entry: Array = STEP_SIGNALS[id]
		var script: GDScript = load(entry[0])
		assert_not_null(script, "%s must load" % entry[0])
		if script == null:
			continue
		var names: Array = []
		for s: Dictionary in script.get_script_signal_list():
			names.append(String(s["name"]))
		assert_true(names.has(entry[1]),
				"step '%s' advances off %s.%s, which no longer exists"
				% [id, entry[0].get_file(), entry[1]])


func test_every_step_is_accounted_for_by_one_of_the_two_tables() -> void:
	# The failure this catches is the FTUE's signature one: a step that advances
	# on nothing at all. It is silent — the strip simply sits there forever — and
	# a new step is exactly how it gets introduced.
	for step: Dictionary in TutorialController._STEPS:
		var id: StringName = step["id"]
		assert_true(STEP_SIGNALS.has(id) or UNSIGNALLED_STEPS.has(id),
				"step '%s' names neither a completion signal nor a reason it " % id
				+ "needs none — if it advances on something new, say so in "
				+ "UNSIGNALLED_STEPS")
		assert_false(STEP_SIGNALS.has(id) and UNSIGNALLED_STEPS.has(id),
				"step '%s' is in both tables" % id)


func test_the_douse_step_advances_on_the_fire_actually_going_out() -> void:
	# The player's bucket, rain and a burnout all end the same way from the
	# strip's side, and only ONE of them is a signal the douse action emits —
	# ActionExtinguishFire calls FireManager.extinguish, which is the private
	# _extinguish every other route also funnels through. That is what makes a
	# single signal on the manager the honest place to listen.
	var src := FileAccess.get_file_as_string(
			"res://scripts/systems/interaction/actions/action_extinguish_fire.gd")
	assert_false(src.is_empty(), "action_extinguish_fire.gd must be readable")
	assert_true(src.contains("FireManager.extinguish("),
			"the douse action no longer goes through FireManager.extinguish, so "
			+ "the FTUE's fire step will never see it")
	var mgr := FileAccess.get_file_as_string("res://scripts/systems/ecology/fire_manager.gd")
	assert_true(mgr.contains("tile_extinguished.emit("),
			"FireManager must report an extinguish, or the step hangs")


func test_the_placement_signals_still_exist() -> void:
	var script: GDScript = load(PLACEMENT_SCRIPT)
	assert_not_null(script, "%s must load" % PLACEMENT_SCRIPT)
	if script == null:
		return
	var names: Array = []
	for s: Dictionary in script.get_script_signal_list():
		names.append(String(s["name"]))
	for signal_name: String in PLACEMENT_SIGNALS:
		assert_true(names.has(signal_name),
				"the build steps hang off TraversalPlacementController.%s, which "
				% signal_name + "no longer exists")


func test_the_second_click_gets_its_own_line_per_traversal() -> void:
	# A ladder, a bridge and a fence are each TWO clicks, and the second one is
	# the half nothing on screen explains. Every type that opens a placement
	# needs a line naming what its x marks mean; the frailejon has no second
	# click and must NOT have one, or the step would be shown pointing at
	# nothing.
	for type: StringName in [&"ladder", &"bridge", &"fence"]:
		assert_ne(TutorialController.endpoint_key_for(type), "",
				"'%s' is placed with a second click but has no line for it" % type)
	assert_eq(TutorialController.endpoint_key_for(&"frailejon"), "",
			"the frailejon is planted by the ring pick itself — no second click")
	# And the step is only ever shown mid-placement.
	for step: Dictionary in TutorialController._STEPS:
		if step["id"] == &"build_endpoint":
			assert_true(bool(step.get("placement_only", false)),
					"the second-click step must be skipped when no placement is open")


func test_only_the_click_steps_carry_a_mouse_glyph() -> void:
	# The glyph exists to disambiguate LEFT from RIGHT, which is the one thing a
	# player can get wrong having read the line correctly. Steps asking for a key
	# (Space) or for nothing (the narrative) must not carry one — a mouse over
	# "press space" teaches the wrong input.
	var expected: Dictionary = {
		&"move": &"left",
		# The magnifier lives in the tile menu, so both finds are right clicks;
		# the bitácora tab is a left click on the book.
		&"discover": &"right",
		&"bitacora": &"left",
		&"build": &"right",
		&"discover_more": &"right",
		&"build_ladder": &"right",
		&"build_endpoint": &"left",
		# The fire arc is the FTUE's second left-then-right pair: walk to it,
		# then open the ring on it.
		&"fire_follow": &"left",
		&"fire_douse": &"right",
	}
	for step: Dictionary in TutorialController._STEPS:
		var id: StringName = step["id"]
		var tag: StringName = step.get("click", &"")
		assert_eq(tag, expected.get(id, &""), "step '%s' click glyph" % id)
		if tag != &"":
			assert_true(TutorialStrip._CLICK_ICONS.has(tag),
					"step '%s' names a glyph that does not exist" % id)


# Every per-type build line: the structures' and the sowable species'.
func _build_keys() -> Array[String]:
	var out: Array[String] = []
	for structure: StructureData in ItemRegistry.STRUCTURES:
		out.append(String(structure.build_hint_key))
	for plant: PlantObjectData in ObjectRegistry.sowable():
		out.append(String(plant.build_hint_key))
	return out


# Every second-click line. A structure placed with one click has none.
func _endpoint_keys() -> Array[String]:
	var out: Array[String] = []
	for structure: StructureData in ItemRegistry.STRUCTURES:
		if structure.endpoint_hint_key != &"":
			out.append(String(structure.endpoint_hint_key))
	return out


func test_the_build_step_asks_for_the_button_the_game_listens_on() -> void:
	# The build line is the FTUE's only right-click, and every per-type variant of
	# it says "right click" in both locales. A glyph disagreeing with the copy is
	# worse than no glyph.
	for step: Dictionary in TutorialController._STEPS:
		if step["id"] != &"build":
			continue
		assert_eq(step.get("click", &""), &"right")
		for key: String in _build_keys():
			for col: int in [1, 2]:
				var line: String = String(_csv_keys[key][col]).to_lower()
				assert_true(line.contains("right click") or line.contains("clic derecho"),
						"%s (col %d) does not ask for a right click" % [key, col])


func test_the_endpoint_step_asks_for_the_button_the_game_commits_on() -> void:
	# The second click of a traversal placement is the FTUE's one place where the
	# button FLIPS mid-action: the right click that opened the ring is answered
	# with a LEFT click on the endpoint. Read off the controller rather than
	# asserted as a constant, because a glyph that disagrees with the code teaches
	# a click the game will ignore — and a right click there CANCELS, so a wrong
	# glyph doesn't merely do nothing, it throws the placement away.
	var src := FileAccess.get_file_as_string(PLACEMENT_SCRIPT)
	assert_false(src.is_empty(), "%s must be readable" % PLACEMENT_SCRIPT)
	assert_true(src.contains("mb.button_index != MOUSE_BUTTON_LEFT"),
			"the endpoint commit is no longer a left click; the FTUE glyph says "
			+ "it is")
	var right := InputEventMouseButton.new()
	right.button_index = MOUSE_BUTTON_RIGHT
	right.pressed = true
	assert_true(TraversalPlacementController._is_cancel(right),
			"a right click on the endpoint no longer cancels")
	for step: Dictionary in TutorialController._STEPS:
		if step["id"] == &"build_endpoint":
			assert_eq(step.get("click", &""), &"left")
	# And the copy agrees: every endpoint line asks for a plain click, never a
	# right one.
	for key: String in _endpoint_keys():
		for col: int in [1, 2]:
			var line: String = String(_csv_keys[key][col]).to_lower()
			assert_false(line.contains("right click") or line.contains("clic derecho"),
					"%s (col %d) asks for a right click on a left-click step"
					% [key, col])


func test_every_step_key_is_translated() -> void:
	var keys: Array = ["UI_SKIP_TUTORIAL"]
	for step: Dictionary in TutorialController._STEPS:
		keys.append(String(step["key"]))
	# The build step swaps in a per-type line; those keys never appear in
	# _STEPS, so the localization scan of scripts/ui is their only other cover.
	keys.append_array(_build_keys())
	keys.append_array(_endpoint_keys())
	for key: String in keys:
		assert_true(_csv_keys.has(key), "%s missing from paramo.csv" % key)
		if not _csv_keys.has(key):
			continue
		var row: Array = _csv_keys[key]
		for col: int in [1, 2]:
			assert_false(String(row[col]).strip_edges().is_empty(),
					"%s has an empty column %d" % [key, col])
			# Lowercase UI copy, in every language (CLAUDE.md's copy convention).
			# NARRATIVE_* is exempt: the convention covers chrome, and in-world
			# narrative copy is explicitly out of its scope — these are sentences
			# in the park's voice, not labels.
			if key.begins_with("NARRATIVE_"):
				continue
			assert_eq(String(row[col]), String(row[col]).to_lower(),
					"%s column %d must be lowercase" % [key, col])


# --- The opening day --------------------------------------------------------

func test_run_starts_after_dawn() -> void:
	# TitleIntro cuts the clock to day_time_of_day once the curtain is up; that
	# value IS the moment the run starts, and RunController's start_run (which
	# resets to midnight) has already happened by then.
	var scene: PackedScene = load(BASE_SCENE)
	assert_not_null(scene)
	var state := scene.get_state()
	var t: float = -1.0
	for i: int in state.get_node_count():
		if state.get_node_name(i) != "TitleIntro":
			continue
		for p: int in state.get_node_property_count(i):
			if state.get_node_property_name(i, p) == "day_time_of_day":
				t = float(state.get_node_property_value(i, p))
	assert_gt(t, 0.0, "gameplay_base must author TitleIntro.day_time_of_day")
	# TimeManager's dawn window is [0.22, 0.30). Start inside it, late.
	assert_between(t, 0.26, 0.32,
			"the run must open a bit after dawn, not at mid-morning")


func test_no_spontaneous_fire_on_the_opening_day() -> void:
	var restore_day: int = TimeManager.day_count
	var restore_first: int = FireManager.profile.first_ignition_day
	FireManager.profile.first_ignition_day = 1

	TimeManager.day_count = 0
	assert_false(FireManager.spontaneous_ignition_allowed(),
			"the world must not light its own fires on day 0")
	TimeManager.day_count = 1
	assert_true(FireManager.spontaneous_ignition_allowed(),
			"fires must resume once the first day is over")

	TimeManager.day_count = restore_day
	FireManager.profile.first_ignition_day = restore_first


func test_opening_balance_covers_the_cheapest_unlock_and_a_build() -> void:
	# The last FTUE step is "build the tool you just bought". It is only
	# completable if the run opens with SOME unlock price plus at least one
	# tile — the cheapest one, since that is the affordable choice.
	var unlocks := UnlockState.new()
	autofree(unlocks)
	var cheapest: float = INF
	for structure: StructureData in ItemRegistry.STRUCTURES:
		cheapest = minf(cheapest, structure.unlock_price)
	for plant: PlantObjectData in ObjectRegistry.sowable():
		cheapest = minf(cheapest, plant.unlock_price)
	assert_gte(float(_season_defaults().starting_tokens),
			cheapest + unlocks.placement_cost_per_tile,
			"starting_tokens must cover the cheapest unlock and at least one "
			+ "placed tile, or the tutorial's build step cannot be finished "
			+ "on day one")


func test_frailejon_is_affordable_at_spawn() -> void:
	# Ladders need an altitude step and bridges need a gap; the frailejon is the
	# only build with no terrain precondition, so it is the FTUE's guaranteed
	# path through the build step whatever the generator dealt. It costs water
	# as well as tokens.
	var unlocks := UnlockState.new()
	autofree(unlocks)
	var due: float = unlocks.unlock_cost_for(&"frailejon") \
			+ unlocks.placement_cost_per_tile
	var season := _season_defaults()
	assert_gte(float(season.starting_tokens), due,
			"a run must open able to buy AND plant one frailejon")
	assert_gte(float(season.starting_water),
			unlocks.water_cost(&"frailejon", 1),
			"planting also spends water from the same opening reserve")


func test_every_buyable_type_has_its_own_build_line() -> void:
	# A type sold in the journal with no build line of its own falls back to the
	# generic "right click a tile" line, which teaches nothing about what the
	# player just bought — the whole point of the per-type copy.
	var journal: CanvasLayer = autofree(
			load("res://scenes/ui/field_journal.tscn").instantiate())
	for node: Node in journal.find_children("*", "JournalKnownSet", true, false):
		for id_str: String in (node as JournalKnownSet).entry_ids:
			assert_ne(TutorialController.build_key_for(StringName(id_str)), "",
					"'%s' is on sale but has no build-step line" % id_str)


func test_unlock_prices_are_ordered_cheapest_verb_first() -> void:
	var unlocks := UnlockState.new()
	autofree(unlocks)
	assert_eq(unlocks.unlock_cost_for(&"ladder"), 10.0)
	assert_eq(unlocks.unlock_cost_for(&"bridge"), 20.0)
	assert_eq(unlocks.unlock_cost_for(&"fence"), 30.0)
	assert_eq(unlocks.unlock_cost_for(&"nonexistent_type"), unlocks.unlock_cost,
			"an unpriced type must fall back, not cost zero")


# --- A find raises the book -----------------------------------------------------

func _at_step(id: StringName, journal: FieldJournal, codex: SpeciesCodex = null) -> TutorialController:
	var t := autofree(TutorialController.new()) as TutorialController
	t._journal = journal
	t._codex = codex
	t._strip = TutorialStrip.new()
	add_child_autofree(t._strip)
	t._running = true
	t._step = _index_of(id)
	return t


func test_the_open_the_journal_steps_are_skipped_while_a_find_holds_it_up() -> void:
	var journal := autofree(FieldJournal.new()) as FieldJournal
	for id: StringName in [&"journal", &"bitacora"]:
		assert_true(_at_step(id, journal)._step_applies(), "%s: shut, so it teaches the way in" % id)
		journal._presenting = 1
		assert_false(_at_step(id, journal)._step_applies(), "%s: the book is on its way" % id)
		journal._presenting = 0


func test_closing_the_book_is_not_asked_of_a_shut_one() -> void:
	var journal := autofree(FieldJournal.new()) as FieldJournal
	var t := _at_step(&"close_journal", journal)
	assert_false(t._step_applies())
	journal._open = true
	assert_true(t._step_applies())


func test_the_shop_line_says_how_to_open_a_shut_book() -> void:
	var journal := autofree(FieldJournal.new()) as FieldJournal
	var t := _at_step(&"shop", journal)
	assert_eq(t._step_key(), "TUTORIAL_JOURNAL")
	journal._open = true
	assert_eq(t._step_key(), "TUTORIAL_SHOP_FRAILEJON")


func test_an_animal_is_not_another_plant() -> void:
	var codex := autofree(SpeciesCodex.new()) as SpeciesCodex
	codex.discover(&"frailejon")
	codex.discover(&"conejo")
	var t := _at_step(&"discover_more", null, codex)
	assert_true(t._step_applies(), "one plant and a rabbit: the step still asks")
	t._on_discovered(&"conejo")
	assert_eq(t._step_progress, 0)
	assert_false(t._completion_pending)
	t._on_discovered(&"chusquea")
	assert_true(t._completion_pending)
