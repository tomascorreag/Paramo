extends GutTest

# Moving between the levels of the action wheel: a group opens a submenu, and right-click
# goes back one level, or closes at the root. Clicks go through the viewport, so what is
# tested includes which control is under the cursor (the wheel is 12 px across, so that is
# usually an item).

# Longer than any one of the menu's transitions.
const SETTLE := 0.45

var _menu: RadialMenu
var _icon: PlaceholderTexture2D


func before_each() -> void:
	_icon = PlaceholderTexture2D.new()
	_icon.size = Vector2(12, 12)
	var layer := CanvasLayer.new()
	layer.layer = 1000
	add_child_autofree(layer)
	_menu = RadialMenu.new()
	_menu.center_icon_texture = _icon
	layer.add_child(_menu)
	watch_signals(_menu)
	_menu.open(Vector2(100, 100), [
		_entry("inspect"),
		_entry("build", [_entry("ladder"), _entry("bridge"), _entry("fence")]),
		_entry("remove"),
	])
	await wait_seconds(SETTLE)


func _entry(id: String, submenu: Array = []) -> Dictionary:
	var entry := {"id": id, "icon": _icon}
	if not submenu.is_empty():
		entry["submenu"] = submenu
	return entry


func _ids() -> Array:
	return _menu._items.map(func(i: RadialMenuItem) -> String: return i.item_data["id"])


func _item(id: String) -> RadialMenuItem:
	return _menu._items[_ids().find(id)]


func _click(at: Vector2, button: MouseButton) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = button
		ev.pressed = pressed
		ev.position = at
		ev.global_position = at
		get_viewport().push_input(ev, true)


func _click_item(id: String, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	_click(_item(id).get_global_rect().get_center(), button)


func _open_build() -> void:
	_click_item("build")
	await wait_seconds(SETTLE)
	assert_eq(_ids(), ["ladder", "bridge", "fence"], "the submenu must be open")


func test_right_click_beside_a_submenu_goes_back() -> void:
	await _open_build()
	_click(Vector2(3, 3), MOUSE_BUTTON_RIGHT)
	await wait_seconds(SETTLE)
	assert_signal_emit_count(_menu, "closed", 0)
	assert_eq(_ids(), ["inspect", "build", "remove"])


func test_right_click_on_a_submenu_item_goes_back() -> void:
	await _open_build()
	_click_item("bridge", MOUSE_BUTTON_RIGHT)
	await wait_seconds(SETTLE)
	assert_signal_emit_count(_menu, "closed", 0)
	assert_signal_emit_count(_menu, "item_selected", 0)
	assert_eq(_ids(), ["inspect", "build", "remove"])


func test_the_level_gone_back_to_works() -> void:
	await _open_build()
	_click(Vector2(3, 3), MOUSE_BUTTON_RIGHT)
	await wait_seconds(SETTLE)
	for item: RadialMenuItem in _menu._items:
		assert_almost_eq(item.modulate.a, 1.0, 0.01)
	# Down again, then up, then act: neither trip may leave the level unusable.
	await _open_build()
	_click(Vector2(3, 3), MOUSE_BUTTON_RIGHT)
	await wait_seconds(SETTLE)
	_click_item("remove")
	assert_signal_emitted_with_parameters(_menu, "item_selected", ["remove"])


func test_right_click_at_the_root_closes() -> void:
	await _open_build()
	_click(Vector2(3, 3), MOUSE_BUTTON_RIGHT)
	await wait_seconds(SETTLE)
	_click(Vector2(3, 3), MOUSE_BUTTON_RIGHT)
	await wait_seconds(SETTLE)
	assert_false(is_instance_valid(_menu))


func test_left_click_beside_a_submenu_closes_every_level() -> void:
	await _open_build()
	_click(Vector2(3, 3), MOUSE_BUTTON_LEFT)
	await wait_seconds(SETTLE)
	assert_false(is_instance_valid(_menu))


# A group clicked while the wheel is still growing: its level must come back full size and
# in place, not frozen where the click caught it.
func test_a_level_left_mid_animation_comes_back_whole() -> void:
	var rest: Array = _menu._items.map(func(i: Control) -> Vector2: return i.position)
	_menu.open(Vector2(100, 100), [
		_entry("inspect"), _entry("build", [_entry("ladder")]), _entry("remove")])
	await wait_frames(2)
	_menu._on_item_clicked(_item("build"))
	await wait_seconds(SETTLE)
	_click(Vector2(3, 3), MOUSE_BUTTON_RIGHT)
	await wait_seconds(SETTLE)
	assert_eq(_ids(), ["inspect", "build", "remove"])
	for i in _menu._items.size():
		assert_almost_eq(_menu._items[i].position, rest[i], Vector2(0.1, 0.1))
		assert_almost_eq(_menu._items[i].scale, Vector2.ONE, Vector2(0.01, 0.01))
