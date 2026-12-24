extends GutTest

# The integer upscale: N from the monitor, stepped down for a window the UI does not fit.

const Display := preload("res://scripts/systems/app/display_manager.gd")

var cfg := DisplayConfig.new()


func test_fullscreen_keeps_the_monitors_scale() -> void:
	for row: Array in [[Vector2i(1280, 720), 3], [Vector2i(1366, 768), 3], [Vector2i(1600, 900), 3],
			[Vector2i(1920, 1080), 4], [Vector2i(2560, 1440), 5], [Vector2i(3440, 1440), 5],
			[Vector2i(3840, 2160), 8]]:
		assert_eq(Display.scale_for(row[0], row[0], cfg), row[1], str(row[0]))


func test_the_windowed_game_keeps_its_scale() -> void:
	assert_eq(Display.scale_for(Vector2i(1920, 1080), Vector2i(1440, 810), cfg), 4)


func test_a_window_too_small_for_the_ui_steps_down() -> void:
	for window: Vector2i in [Vector2i(1280, 640), Vector2i(800, 600), Vector2i(960, 470)]:
		var n: int = Display.scale_for(Vector2i(1920, 1080), window, cfg)
		assert_gte(window.x / n, Display.MIN_VIEW.x, str(window))
		assert_gte(window.y / n, Display.MIN_VIEW.y, str(window))


func test_the_scale_never_reaches_zero() -> void:
	assert_eq(Display.scale_for(Vector2i(1920, 1080), Vector2i(200, 100), cfg), 1)
