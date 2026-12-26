extends Node

## Prices the frame on which it starts to rain, in the live game, on web or desktop.
##
##   web:      python scripts/tools/run_web_profile.py --extra "profile=rain&seed=26"
##   desktop:  --path . --scene res://scenes/main.tscn -- --profile=rain --seed=26
##
## It rains twice, with a dry spell between. A dear first onset and a cheap second
## one is a ONE-TIME cost (a shader compiled on its first draw), which a warm-up
## removes; two dear onsets would be work the game repeats for every storm. The dry
## and wet medians are reported beside them, because rain that is merely expensive
## to draw is a different fault from a hitch.
##
## `cold` (`&cold`, `--cold`) makes the rain shader's source unique, so neither
## Godot's cache nor the desktop driver's can answer for it. The browser needs no
## such thing: run_web_profile.py starts it with an empty profile.
##
## `nowarm` turns off RainLayer's warm-up, for the other arm of the comparison.

const _RAIN_SHADER := "res://assets/shaders/rain.gdshader"
const _Web := preload("res://scripts/debug/profile_web.gd")

## Frames after the world is up before anything is timed: the loading screen's fade
## and the world's own first draws would otherwise be in the baseline.
const SETTLE_FRAMES: int = 300
const DRY_FRAMES: int = 240
const WET_FRAMES: int = 240
## An onset is judged on this many frames after the first wet one.
const ONSET_FRAMES: int = 12
const RAMP_SECONDS: float = 1.5
const HELD_AMOUNT: float = 0.6

var cold: bool = false

var _world_up: bool = false
var _settle: int = 0
var _phase: int = -1
var _phase_frames: int = 0
var _phase_seconds: float = 0.0
var _last_us: int = 0
## Frame times per phase: dry, wet, dry, wet.
var _times: Array[PackedFloat32Array] = []
## Frames the rain was drawn before the first onset, i.e. a warm-up or a leak.
var _drawn_early: int = 0
var _weather: DayNightSceneController
var _rain: RainLayer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if cold:
		(load(_RAIN_SHADER) as Shader).code += "\n// cold %d\n" % Time.get_ticks_usec()
	_weather = get_tree().get_first_node_in_group(DayNightSceneController.GROUP)
	_rain = get_tree().get_first_node_in_group(RainLayer.GROUP)
	# The boot roll can rain on the title screen, which would pay the first draw here.
	_weather.reset_weather_dry()
	_weather.set_rain_override(0.0)
	var world := get_tree().get_first_node_in_group(&"procedural_world")
	world.connect(&"generation_finished", func() -> void: _world_up = true)


func _process(delta: float) -> void:
	var now := Time.get_ticks_usec()
	var ms: float = float(now - _last_us) / 1000.0
	_last_us = now

	if _phase < 0:
		if _rain._quad.visible:
			_drawn_early += 1
		if not _world_up:
			return
		if _settle == 0:
			_enter_play()
		_settle += 1
		if _settle > SETTLE_FRAMES:
			_begin(0)
		return

	_times[_phase].append(ms)
	_phase_frames += 1
	_phase_seconds += delta
	var raining: bool = _phase % 2 == 1
	if raining:
		_set_rain(minf(_phase_seconds / RAMP_SECONDS, 1.0) * HELD_AMOUNT)
	if _phase_frames < (WET_FRAMES if raining else DRY_FRAMES) \
			or (raining and _phase_seconds < RAMP_SECONDS + 1.0):
		return
	if _phase < 3:
		_begin(_phase + 1)
	else:
		_report()
		set_process(false)
		if not OS.has_feature("web"):
			get_tree().quit()


func _begin(phase: int) -> void:
	_phase = phase
	_phase_frames = 0
	_phase_seconds = 0.0
	_times.append(PackedFloat32Array())
	# The first drop, as the weather's own ramp gives it: a little above nothing.
	_set_rain(0.002 if phase % 2 == 1 else 0.0)


func _set_rain(amount: float) -> void:
	_weather.set_rain_override(amount)
	_rain.set_amount(amount)


func _enter_play() -> void:
	var intro := get_tree().current_scene.find_child("TitleIntro", true, false)
	if intro != null:
		intro.free()
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	SeasonManager.phase = SeasonManager.Phase.ACTIVE
	TimeManager.paused = false
	TimeManager.set_time(0.45)
	(get_tree().get_first_node_in_group(&"player").get_node(^"Camera2D") as PlayerCamera).finish_pan()


func _report() -> void:
	var lines: Array[String] = [
		"=== rain onset (%s, %s%s) ===" % [_Web._gl_renderer(),
				DisplayServer.window_get_size(), (", cold" if cold else "")
				+ (", no warm-up" if Engine.has_meta(RainLayer.SKIP_WARM_UP) else "")],
		"rain drawn on %d frames before the first onset" % _drawn_early,
	]
	var names: Array[String] = ["dry", "FIRST rain", "dry again", "SECOND rain"]
	for i in _times.size():
		var all := _times[i].duplicate()
		all.sort()
		var opening := _times[i].slice(0, ONSET_FRAMES)
		var row: Array[String] = []
		for t: float in opening:
			row.append("%.1f" % t)
		opening.sort()
		lines.append("%-12s median %6.2f ms  p95 %6.2f  worst of first %d: %7.2f ms   [%s]" % [
				names[i], all[all.size() / 2], all[int(all.size() * 0.95)],
				ONSET_FRAMES, opening[-1], " ".join(row)])
	var text: String = "\n".join(lines)
	print(text)
	if OS.has_feature("web"):
		var payload := {"text": text, "adapter": _Web._gl_renderer(),
				"software_rasterizer": _Web._software_rasterizer()}
		JavaScriptBridge.eval("fetch('/__profile', {method: 'POST', body: %s}).catch(function () {});"
				% JSON.stringify(JSON.stringify(payload)), true)
