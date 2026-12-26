extends GutTest

# ===========================================================================
# RainLayer — the logical-resolution buffer
# ===========================================================================
# Rain must never be drawn straight to the window: the shader would run once per
# DEVICE pixel and was 55-70% of the web frame on an integrated GPU. That the
# picture is unchanged is a rendering question; what is pinned here is that the
# rect lives in the buffer, the buffer is the logical size, and the camera's
# fraction of a pixel lands on the quad.

var rain: RainLayer


func before_each() -> void:
	rain = load("res://scenes/vfx/rain.tscn").instantiate()
	add_child_autofree(rain)


func test_the_rain_rect_is_drawn_into_a_logical_size_buffer() -> void:
	assert_true(rain._rect.get_parent() is SubViewport)
	var logical := Vector2i(rain.get_viewport().get_visible_rect().size.ceil())
	assert_eq(rain._buffer.size, logical + Vector2i.ONE, "logical size, one spare pixel")


func test_a_dry_layer_draws_nothing() -> void:
	await wait_process_frames(RainLayer.WARM_FRAMES + 2)
	assert_false(rain._quad.visible, "dry once the warm-up is over")
	rain.set_amount(0.6)
	assert_true(rain._quad.visible)
	rain.set_amount(0.0)
	assert_false(rain._quad.visible)
	assert_eq(rain._buffer.render_target_update_mode, SubViewport.UPDATE_WHEN_VISIBLE,
		"an undrawn quad must also stop the buffer")


## A hidden rect never compiles its shader, and the first storm paid for it.
func test_the_rain_pass_is_drawn_dry_while_the_map_loads() -> void:
	assert_true(rain._rect.visible and rain._quad.visible, "drawn")
	assert_eq(rain.get_amount(), 0.0, "with nothing falling")
	rain.set_amount(0.0)
	assert_true(rain._quad.visible, "the weather's own dry push does not end it")


func test_the_warm_up_does_not_dry_a_storm() -> void:
	rain.set_amount(0.6)
	await wait_process_frames(RainLayer.WARM_FRAMES + 2)
	assert_true(rain._quad.visible)
	assert_eq(rain.get_amount(), 0.6)


func test_the_camera_fraction_goes_on_the_quad() -> void:
	var cam := Camera2D.new()
	add_child_autofree(cam)
	cam.make_current()
	cam.position = Vector2(500.25, 300.75)
	cam.force_update_scroll()
	rain.set_amount(1.0)
	rain._process(0.016)
	var origin: Vector2 = rain._mat.get_shader_parameter(RainLayer.PARAM_CAMERA)
	assert_eq(origin, origin.floor(), "the buffer holds whole world pixels")
	var exact := cam.get_screen_center_position() - rain._vp_size * 0.5
	assert_almost_eq(origin - rain._quad.position, exact, Vector2(0.001, 0.001))
