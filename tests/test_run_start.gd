extends GutTest

# Guards the hand-over from the title screen to the run: nothing runs behind the
# language boxes, and the day opens at the hour the title was given, whether the
# player watched the cinematic or skipped it. RunController and TitleIntro are the
# real ones; only the title's timings are cut short.

const TITLE_SCENE: PackedScene = preload("res://scenes/ui/title_intro.tscn")
const SeasonSnapshot = preload("res://tests/fixtures/season_snapshot.gd")

const DAWN: float = 0.29

var _season: SeasonSnapshot
var _window_mode: DisplayServer.WindowMode


func before_each() -> void:
	_season = SeasonSnapshot.new()
	_window_mode = DisplayServer.window_get_mode()   # the pick asks for fullscreen
	SeasonManager.phase = SeasonManager.Phase.IDLE
	TimeManager.paused = false


func after_each() -> void:
	if DisplayServer.window_get_mode() != _window_mode:
		DisplayServer.window_set_mode(_window_mode)
	_season.restore()
	ResourceLedger.reset()


## The title at its language boxes, with a run waiting on it.
func _title_and_run() -> TitleIntro:
	var title := TITLE_SCENE.instantiate() as TitleIntro
	title.night_time_of_day = 0.0
	title.day_time_of_day = DAWN
	title.start_delay = 0.0
	title.curtain_fade_in = 0.05
	title.title_fade_in = 0.05
	title.title_fade_in_delay = 0.0
	title.static_hold = 5.0   # stop there: the clock is what is looked at
	title.skip_fade_duration = 0.05
	add_child_autofree(title)
	var run := RunController.new()
	run.debug_controls = false
	add_child_autofree(run)
	return title


func test_the_run_waits_for_a_language() -> void:
	var title := _title_and_run()
	await wait_physics_frames(10)
	assert_true(title.is_awaiting_click(), "precondition: the boxes are up")
	assert_eq(SeasonManager.phase, SeasonManager.Phase.IDLE, "no run behind the boxes")
	assert_true(TimeManager.paused, "and no time passing")
	assert_eq(TimeManager.time_of_day, 0.0, "it is still night")

	title._begin_from_click()
	assert_eq(SeasonManager.phase, SeasonManager.Phase.ACTIVE, "the pick starts it")
	assert_false(TimeManager.paused)


func test_the_day_opens_at_the_titles_hour() -> void:
	var title := _title_and_run()
	await wait_physics_frames(3)
	title._begin_from_click()
	assert_almost_eq(TimeManager.time_of_day, 0.0, 0.001, "control: the run itself starts at midnight")
	await wait_seconds(0.3)
	assert_almost_eq(TimeManager.time_of_day, DAWN, 0.01, "daylight by the time the curtain is up")


func test_skipping_the_cinematic_opens_at_the_same_hour() -> void:
	var title := _title_and_run()
	title.curtain_fade_in = 30.0   # skipped long before the curtain is solid
	await wait_physics_frames(3)
	title._begin_from_click()
	await wait_physics_frames(2)
	assert_almost_eq(TimeManager.time_of_day, 0.0, 0.001, "control: not there yet")
	var esc := InputEventAction.new()
	esc.action = &"ui_cancel"
	esc.pressed = true
	title._input(esc)
	await wait_seconds(0.3)
	assert_almost_eq(TimeManager.time_of_day, DAWN, 0.01)
