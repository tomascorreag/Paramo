@tool
extends SceneTree

# ============================================================================
# preview_camera_trap.gd — a camera trap on a real map, and its viewer
# ============================================================================
#
# Loads level1 and, at noon and then at 01:00 with the real night tint, stands a
# camera trap beside the player through TileInteractionController, walks a
# rabbit into its range and lets the trap trip BY ITSELF. Writes to --out
# (default preview_out/camera_trap):
#   day_before / day_flash / day_after, night_* the same    world crops
#   range_day / range_night     right click on the trap: its menu and the outline
#   viewer_new_* / _miss_* / _loose_* / _drag_*   the monitor with a new picture, a box in
#                               the wrong place, one too big, and one being dragged
#   viewer_found / _print1..3 / journal_animal      the animal found, its polaroid coming out
#                               of the monitor, and the journal page that opens by itself
#   viewer_next / _new_* / _rest   the next new pictures, and the fan once none is left
#   viewer_hover* / _grow / _large_*   the fan open around one, and that one enlarged
#   viewer_full_*               a full card
#   journal_plant               the page a first inspected plant opens by itself
#   viewer_empty                nothing on the card
#
# The clicks and drags are real mouse events pushed at the window, so they prove the picture is
# reachable by the mouse and lands where `TrapPhotoData.subject` says. Exits 1 when a
# click or a find does not do what it should.
#
# Exits 1 when the trap never trips, or when the flash does not brighten the
# ground around the camera (measured on the crop, before vs flash).
#
# No game class is named here as a type: a --script tool compiles before the
# autoloads exist, and the trap and the controller both use them.
#
# Needs a rendering context (no --headless):
#   godot --path . --script res://scripts/tools/preview_camera_trap.gd
#
# ============================================================================

const SCENE := "res://scenes/maps/level1.tscn"
const NO_CELL := Vector2i(-99999, -99999)
const CROP := Vector2i(200, 130)
const HOURS: Array = [["day", 12.0], ["night", 1.0]]

var _out := "res://preview_out/camera_trap/"
var _map: Node
var _failed: bool = false


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("preview_camera_trap needs a rendering context. Drop --headless.")
		quit(1)
		return
	_out = ToolArgs.out_dir(_out)
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	_map = load(SCENE).instantiate()
	root.add_child(_map)
	_run.call_deferred()


func _run() -> void:
	var spawner: Node
	for _i in 4000:
		await process_frame
		spawner = get_first_node_in_group(&"fauna_spawner")
		if spawner != null and not spawner.live().is_empty():
			break
	if spawner == null or spawner.live().is_empty():
		push_error("preview_camera_trap: no animal spawned.")
		quit(1)
		return
	for path: String in ["TitleIntro", "HUD", "Tutorial", "FireAuraLayer"]:
		var n := _map.find_child(path, true, false)
		if n != null:
			n.queue_free()
	# The title suspends the reticle overlay and was freed before giving it back.
	var overlay: Node2D = get_first_node_in_group(&"ux_overlay")
	overlay.process_mode = Node.PROCESS_MODE_INHERIT
	overlay.visible = true
	await process_frame
	root.get_node(^"/root/ResourceLedger").call(&"set_amount", &"tokens", 100.0)
	var ctl: Node = get_first_node_in_group(&"tile_interaction_controller")
	var pf: Node = ctl.pathfinder
	# The animals must not think while we place them by hand.
	spawner.set_process(false)
	var rabbit: Node2D = spawner.live()[0]
	var trap: Node2D
	var rabbit_cell := Vector2i.ZERO
	for entry: Array in HOURS:
		if trap != null:
			ctl.remove_at(trap.cell)
			await process_frame
		root.get_node(^"/root/TimeManager").call(&"set_time", float(entry[1]) / 24.0)
		var spot := _free_cell(ctl)
		if spot == NO_CELL:
			push_error("preview_camera_trap: nowhere to build beside the player.")
			quit(1)
			return
		ctl.place_camera_trap(spot)
		trap = pf.grid().occupant_at(spot)
		# All of them: a neighbour already in range would trip it before the "before" shot.
		for other: Node in spawner.live():
			other.hide_now()
		_aim(trap)
		await _wait(3.0)
		var at := _screen(trap)
		var before := _grab(at)
		_save(before, "%s_before" % entry[0])
		for d: Vector2i in [Vector2i(2, 0), Vector2i(0, 2), Vector2i(-2, 0), Vector2i(0, -2), Vector2i(1, 1)]:
			if pf.grid().is_walkable(spot + d) and absf(pf.altitude_center(spot + d) - pf.altitude_center(spot)) <= 1.0:
				rabbit_cell = spot + d
				break
		rabbit.place_at(rabbit_cell)
		rabbit.state = 0
		rabbit.visible = true
		rabbit.modulate.a = 1.0
		for _i in 120:
			if not trap.captures.is_empty():
				break
			await process_frame
		if trap.captures.is_empty():
			push_error("preview_camera_trap: the trap never tripped (%s)." % entry[0])
			_failed = true
			continue
		await process_frame
		await process_frame
		var flash := _grab(at)
		_save(flash, "%s_flash" % entry[0])
		var gain := _luma(flash) - _luma(before)
		print("%s: crop luma %.3f -> %.3f (+%.3f)" % [entry[0], _luma(before), _luma(flash), gain])
		if not gain >= 0.02:  # NaN fails too
			push_error("preview_camera_trap: the %s flash does not light anything." % entry[0])
			_failed = true
		await _wait(1.2)
		_save(_grab(at), "%s_after" % entry[0])
		await _right_click(ctl, spot, "range_%s" % entry[0])

	var viewer: Node = get_first_node_in_group(&"camera_trap_viewer")
	for _i in 4:
		trap.take_picture(rabbit.species)
	await _find_the_animal(viewer, ctl, trap)
	await _inspect_a_plant(ctl)
	while trap.captures.size() < trap.CARD_SIZE:
		trap.take_picture(rabbit.species)
	for capture: Dictionary in trap.captures:
		trap.mark_found(capture)
	viewer.open(trap)
	await create_timer(1.5, true).timeout
	_save(root.get_texture().get_image(), "viewer_full_rest")
	for i: int in [1, 6, 11]:
		_point(viewer._fan, Vector2(viewer._fan.place(i).x, viewer._fan.rest_at(i)) / viewer._fan.size)
		await create_timer(0.7, true).timeout
		_save(root.get_texture().get_image(), "viewer_full_%d" % i)
	viewer.close()
	trap.captures.clear()
	viewer.open(trap)
	await _frames(3)
	_save(root.get_texture().get_image(), "viewer_empty")
	viewer.close()
	quit(1 if _failed else 0)


func _find_the_animal(viewer: Node, ctl: Node, trap: Node2D) -> void:
	var codex: Node = get_first_node_in_group(&"species_codex")
	var journal: Node = get_first_node_in_group(&"journal")
	var id: StringName = trap.captures[0]["species"].id
	var animal: Rect2
	for locale: String in ["en_GB", "es_CO"]:
		root.get_node(^"/root/LocaleManager").call(&"set_locale", locale)
		ctl.view_camera_trap(trap)
		await create_timer(0.6, true).timeout
		_check(viewer.is_annotating() and viewer._new == 0, "the new picture was not the first thing shown")
		_save(root.get_texture().get_image(), "viewer_new_" + locale)
		_point(viewer._photo, Vector2(0.62, 0.3))
		await _frames(3)
		_check(viewer._reticle.visible and Input.mouse_mode == Input.MOUSE_MODE_HIDDEN,
				"the reticle did not replace the pointer over the glass")
		_point(viewer._panel, Vector2(0.5, 0.09))
		await _frames(3)
		_check(not viewer._reticle.visible and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE,
				"the pointer did not come back on the casing")
		await _drag(viewer._photo, Rect2(0.06, 0.05, 0.12, 0.15))
		_check(viewer._title.text == "UI_TRAP_MISS", "the box beside the animal never reached the picture")
		_save(root.get_texture().get_image(), "viewer_miss_" + locale)
		await _drag(viewer._photo, Rect2(0.05, 0.01, 0.9, 0.98))
		_check(viewer._title.text == "UI_TRAP_LOOSE", "a box round everything was not called loose")
		_save(root.get_texture().get_image(), "viewer_loose_" + locale)
		_check(not codex.is_known(id), "a wrong box identified the animal")
		animal = trap.captures[0]["photo"].subject.grow(0.015)
		if locale == "en_GB":
			viewer.close()
	await _drag(viewer._photo, animal, "viewer_drag")
	_check(codex.is_known(id), "a box round the animal did not identify it")
	await create_timer(0.16, true).timeout
	_check(viewer._glow.flash > 0.0, "the box round the animal did not light up")
	_save(root.get_texture().get_image(), "viewer_box_flash")
	await create_timer(0.54, true).timeout
	_save(root.get_texture().get_image(), "viewer_found")
	await create_timer(0.5, true).timeout
	for i in 3:
		_save(root.get_texture().get_image(), "viewer_print%d" % (i + 1))
		await create_timer(0.5, true).timeout
	await create_timer(2.2, true).timeout
	_save(root.get_texture().get_image(), "journal_animal")
	_check(journal.is_open() and journal.shows(id), "the journal did not open on the animal")
	_check(journal._plates()[0]._held != null and journal._plates()[0]._held.is_visible_in_tree(),
			"the page does not show the picture just found (preview_journal_album.gd has the rest)")
	journal.close()
	await create_timer(1.0, true).timeout

	ctl.view_camera_trap(trap)
	await create_timer(0.6, true).timeout
	_check(viewer.is_annotating(), "the other new pictures did not come up")
	_save(root.get_texture().get_image(), "viewer_next")
	while viewer.is_annotating():
		var before: int = viewer._new
		_save(root.get_texture().get_image(), "viewer_new_%d" % before)
		await _drag(viewer._photo, trap.captures[before]["photo"].subject.grow(0.015))
		await create_timer(3.4, true).timeout
		if viewer._new == before:
			_check(false, "the monitor did not move on")
			viewer.close()
			return
	await create_timer(0.8, true).timeout
	_check(viewer.is_open() and not viewer._panel.visible, "the monitor stayed with nothing new")
	_save(root.get_texture().get_image(), "viewer_rest")
	var fan: Control = viewer._fan
	for i: int in range(fan.count() - 1, -1, -1):
		var at := Vector2(fan.place(i).x, fan.rest_at(i)) / fan.size
		_point(fan, at)
		await create_timer(0.5, true).timeout
		_check(fan.spread and fan.focus == i, "the fan did not open around the polaroid")
		if i == 1:
			_save(root.get_texture().get_image(), "viewer_hover")
		_click(fan, at)
		_check(viewer.is_enlarged(), "a click on a polaroid did not enlarge it")
		await create_timer(0.07, true).timeout
		if i == 1:
			_save(root.get_texture().get_image(), "viewer_grow")
		await create_timer(0.4, true).timeout
		_save(root.get_texture().get_image(), "viewer_large_%d" % i)
		_click(viewer._big, Vector2(0.06, 0.1))
		await create_timer(0.4, true).timeout
		_check(viewer.is_open() and not viewer.is_enlarged(), "a click did not put the polaroid back")
	viewer.close()


# The player's own right click on the trap's tile, then away again.
func _right_click(ctl: Node, cell: Vector2i, name: String) -> void:
	var at: Vector2 = root.get_final_transform() * root.get_canvas_transform() \
			* ctl.pathfinder.cell_visual_center(cell)
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_RIGHT
	e.pressed = true
	e.position = at
	e.global_position = at
	root.push_input(e)
	await _wait(0.6)
	_save(root.get_texture().get_image(), name)
	var overlay: Node = get_first_node_in_group(&"ux_overlay")
	_check(overlay._area.is_visible_in_tree() and overlay._area.modulate.a > overlay._area._STRENGTH - 0.01, "the right click did not outline the range")
	_check(ctl._menu != null, "the right click opened no menu")
	ctl._close_menu()
	_check(not overlay._area.visible, "the outline outlived the menu")


func _inspect_a_plant(ctl: Node) -> void:
	var codex: Node = get_first_node_in_group(&"species_codex")
	var journal: Node = get_first_node_in_group(&"journal")
	var action: RefCounted = load("res://scripts/systems/interaction/actions/action_inspect.gd").new()
	for r in range(1, 12):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var ctx: RefCounted = ctl._build_context(ctl.player.current_cell + Vector2i(dx, dy))
				# Not is_available: that also wants the plant within arm's reach.
				if ctx.tile == null or action.species_at(ctx) == &"":
					continue
				var id: StringName = ctx.occupant().occupant_kind()
				if codex.is_known(id):
					continue
				action.execute(ctx)
				_check(not journal.is_open(), "the journal covered the plant's flash")
				await create_timer(3.0, true).timeout
				_save(root.get_texture().get_image(), "journal_plant")
				_check(journal.is_open() and journal.shows(id), "the journal did not open on the plant")
				journal.close()
				await create_timer(1.0, true).timeout
				return
	_check(false, "no unidentified plant near the player")


# The mouse moved to `uv` of `on`.
func _point(on: Control, uv: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = root.get_final_transform() * on.get_global_transform_with_canvas() * (uv * on.size)
	e.global_position = e.position
	root.push_input(e)


# A left click at `uv` of `on`, through the window like the player's.
func _click(on: Control, uv: Vector2) -> void:
	var at: Vector2 = root.get_final_transform() * on.get_global_transform_with_canvas() * (uv * on.size)
	for pressed: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = at
		e.global_position = at
		root.push_input(e)


# The left button pressed at one corner of `box`, dragged and let go at the other. The box
# half way is saved under `shot`.
func _drag(on: Control, box: Rect2, shot: String = "") -> void:
	var to_window: Transform2D = root.get_final_transform() * on.get_global_transform_with_canvas()
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = to_window * (box.position * on.size)
	press.global_position = press.position
	root.push_input(press)
	for step in 5:
		var move := InputEventMouseMotion.new()
		move.button_mask = MOUSE_BUTTON_MASK_LEFT
		move.position = to_window * (box.position.lerp(box.end, (step + 1) / 5.0) * on.size)
		move.global_position = move.position
		root.push_input(move)
		await _frames(2)
		if step == 3 and shot != "":
			_save(root.get_texture().get_image(), shot)
	var release := press.duplicate() as InputEventMouseButton
	release.pressed = false
	release.position = to_window * (box.end * on.size)
	release.global_position = release.position
	root.push_input(release)
	await _frames(3)


func _check(ok: bool, what: String) -> void:
	if not ok:
		push_error("preview_camera_trap: %s." % what)
		_failed = true


func _free_cell(ctl: Node) -> Vector2i:
	var action: RefCounted = load("res://scripts/systems/interaction/actions/action_build_camera_trap.gd").new()
	action.unlock_id = &""
	for d: Vector2i in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(-1, 0),
			Vector2i(0, -1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
		var cell: Vector2i = ctl.player.current_cell + d
		if action.is_available(ctl._build_context(cell)):
			return cell
	return NO_CELL


# The title's camera may still hold the view; ours is made current over the trap.
func _aim(trap: Node2D) -> void:
	for c: Node in _map.find_children("*", "Camera2D", true, false):
		c.set_process(false)
		c.set_physics_process(false)
	var cam := Camera2D.new()
	root.add_child(cam)
	cam.global_position = trap.global_position \
			+ Vector2(0.0, (trap.get_node(^"Sprite2D") as Sprite2D).offset.y)
	cam.make_current()


func _screen(trap: Node2D) -> Vector2:
	var sprite := trap.get_node(^"Sprite2D") as Sprite2D
	return root.get_screen_transform() * sprite.get_global_transform_with_canvas() \
			* Vector2(0.0, sprite.offset.y)


func _scale() -> int:
	return maxi(1, int(roundf(root.get_screen_transform().get_scale().x)))


func _grab(at: Vector2) -> Image:
	var img := root.get_texture().get_image()
	var size := CROP * _scale()
	return img.get_region(Rect2i(Vector2i(at) - size / 2, size).intersection(
			Rect2i(Vector2i.ZERO, img.get_size())))


func _luma(img: Image) -> float:
	var small := img.duplicate() as Image
	small.resize(35, 25, Image.INTERPOLATE_BILINEAR)
	var sum: float = 0.0
	for y in small.get_height():
		for x in small.get_width():
			sum += small.get_pixel(x, y).get_luminance()
	return sum / float(small.get_width() * small.get_height())


func _save(img: Image, name: String) -> void:
	img.save_png(ProjectSettings.globalize_path("%s%s.png" % [_out, name]))


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _frames(n: int) -> void:
	for _i in n:
		await process_frame
