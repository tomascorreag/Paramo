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
#   viewer_en_GB / viewer_es_CO / viewer_empty              whole window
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
const CROP := Vector2i(140, 100)
const HOURS: Array = [["day", 12.0], ["night", 1.0]]

var _out := "res://preview_out/camera_trap/"
var _map: Node
var _failed: bool = false


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("preview_camera_trap needs a rendering context. Drop --headless.")
		quit(1)
		return
	var argv := OS.get_cmdline_user_args()
	for i in argv.size():
		if argv[i] == "--out" and i + 1 < argv.size():
			_out = argv[i + 1].trim_suffix("/") + "/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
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
			ctl.remove_camera_trap(trap.cell)
			await process_frame
		root.get_node(^"/root/TimeManager").call(&"set_time", float(entry[1]) / 24.0)
		var spot := _free_cell(ctl)
		if spot == NO_CELL:
			push_error("preview_camera_trap: nowhere to build beside the player.")
			quit(1)
			return
		ctl.place_camera_trap(spot)
		trap = pf.grid().occupant_at(spot)
		rabbit.hide_now()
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

	var viewer: Node = get_first_node_in_group(&"camera_trap_viewer")
	for _i in 4:
		trap.take_picture(rabbit.species)
	for locale: String in ["en_GB", "es_CO"]:
		root.get_node(^"/root/LocaleManager").call(&"set_locale", locale)
		ctl.view_camera_trap(trap.cell)
		await _frames(3)
		_save(root.get_texture().get_image(), "viewer_" + locale)
		viewer.close()
	trap.captures.clear()
	viewer.open(trap)
	await _frames(3)
	_save(root.get_texture().get_image(), "viewer_empty")
	viewer.close()
	quit(1 if _failed else 0)


func _free_cell(ctl: Node) -> Vector2i:
	var action: RefCounted = load("res://scripts/systems/actions/action_build_camera_trap.gd").new()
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
