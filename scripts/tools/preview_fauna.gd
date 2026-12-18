@tool
extends SceneTree

# ============================================================================
# preview_fauna.gd — look at the animals on a real map
# ============================================================================
#
# Loads level1, waits for generation, strips the atmosphere (night tint, fog,
# HUD), then:
#   fauna_wide.png   camera on the first animal, everything around it
#   fauna_strip.png  that animal hopping one cell in each of the four
#                    directions, one crop per rendered animation frame, upscaled
#
# Needs a rendering context (no --headless):
#   godot --path . --script res://scripts/tools/preview_fauna.gd -- --out preview_out/fauna
#
# Exit 1 when no animal spawned or the strip never changed frame.
#
# ============================================================================

const SCENE := "res://scenes/maps/level1.tscn"
const CROP := Vector2i(48, 40)          # logical px around the animal
const UPSCALE := 4

var _out := "res://preview_out/fauna/"
var _map: Node
var _frames: int = 0
var _phase: int = 0
var _animal: Node2D
var _cam: Camera2D
var _strip: Array[Image] = []
var _last_region := Rect2()
var _dirs: Array[Vector2i] = []
var _settle: int = 0
var _view := Vector2.INF


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("preview_fauna needs a rendering context. Drop --headless.")
		quit(1)
		return
	var argv := OS.get_cmdline_user_args()
	for i in argv.size():
		if argv[i] == "--out" and i + 1 < argv.size():
			_out = argv[i + 1]
	if not _out.ends_with("/"):
		_out += "/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
	DisplayServer.window_set_size(Vector2i(1440, 810))
	if current_scene != null:
		current_scene.queue_free()
	_map = load(SCENE).instantiate()
	root.add_child(_map)


func _process(_delta: float) -> bool:
	_frames += 1
	match _phase:
		0:
			var spawner := root.get_tree().get_first_node_in_group(&"fauna_spawner")
			if spawner == null or (spawner.call(&"live") as Array).is_empty():
				if _frames > 4000:
					push_error("preview_fauna: no animal spawned.")
					quit(1)
					return true
				return false
			_strip_atmosphere()
			var live: Array = spawner.call(&"live")
			print("%d animal(s):" % live.size())
			for a in live:
				print("  %s home %s alt %.1f" % [a.species.id, a.home_cell, a.current_altitude()])
			# Price the whole herd's frame: 600 ticks at 60 Hz, brains and
			# movement included (rendering is the engine's, not counted here).
			spawner.set_process(false)
			var t0 := Time.get_ticks_usec()
			for _i in 600:
				spawner.call(&"tick", 1.0 / 60.0)
			var us: float = float(Time.get_ticks_usec() - t0) / 600.0
			print("tick: %.1f us/frame for %d animal(s) (%.1f us each), hour %.1f"
					% [us, live.size(), us / live.size(),
					float(root.get_node(^"/root/TimeManager").get(&"time_of_day")) * 24.0])
			_activity_sweep(spawner, live)
			# Drive one that is out (and fully faded in) by hand from here.
			_animal = live[0]
			for a in live:
				if a.is_out() and a.modulate.a >= 1.0:
					_animal = a
					break
			_cam = _find_camera(root)
			_cam.position_smoothing_enabled = false
			_aim()
			_phase = 1
			_settle = _frames + 10
			return false
		1:
			if _frames < _settle:
				return false
			var s := _animal.get_node(^"Sprite2D") as Sprite2D
			print("animal pos %s canvas %s | sprite tex %s region %s offset %s visible %s | cam %s zoom %s | content %s img %s"
					% [_animal.global_position, _animal.get_global_transform_with_canvas().origin,
					s.texture, s.region_rect, s.offset, s.is_visible_in_tree(),
					_cam.global_position, _cam.zoom, root.content_scale_size, root.get_texture().get_size()])
			_save(_grab_world(), "wide")
			_dirs = _pick_dirs()
			_phase = 2
			return false
		2:
			if not _animal.is_moving():
				if _dirs.is_empty():
					_finish()
					return true
				var d: Vector2i = _dirs.pop_front()
				_animal.follow_path([_animal.current_cell + d] as Array[Vector2i])
			_animal.tick_movement(1.0 / 60.0)
			_aim()
			var sprite := _animal.get_node(^"Sprite2D") as Sprite2D
			if sprite.region_rect != _last_region:
				_last_region = sprite.region_rect
				# One frame late on purpose: the change is drawn next frame.
				_settle = _frames + 1
			if _frames == _settle:
				_strip.append(_crop(_grab_world()))
			return false
	return false


# Through the real level's spawner, clock and season: set each hour, give the
# animals 20 s to walk home or come out, count who is out. Then park the clock
# at the species' busiest hour for the strip. Rain is whatever the level's
# weather is doing (printed).
func _activity_sweep(spawner: Node, live: Array) -> void:
	var clock := root.get_node(^"/root/TimeManager")
	var env: Vector3 = spawner.call(&"environment")
	print("season dry=%s rain=%.2f" % [env.y > 0.5, env.z])
	var row := "out by hour:"
	var best_hour := 0
	var best := -1
	# Look at one rabbit's home for the whole sweep, so the in-view rules are
	# actually exercised (the player's camera rarely has a burrow in frame).
	# The loop runs no engine frames, so no camera rewrites this meanwhile.
	var pf := root.get_tree().get_first_node_in_group(&"pathfinder") as Pathfinder
	var watched: Animal = live[0]
	var hw: Vector2 = pf.cell_to_world(watched.home_cell)
	hw.y -= pf.altitude_center(watched.home_cell) * Pathfinder.HALF_STEP_PX
	var saved_xf: Transform2D = root.canvas_transform
	root.canvas_transform = Transform2D(0.0, root.get_visible_rect().size * 0.5 - hw)
	var flips := 0
	var flips_seen := 0
	var seen_frames := 0
	var was: Array[bool] = []
	for a in live:
		was.append(a.visible)
	for h in 24:
		clock.call(&"set_time", (h + 0.5) / 24.0)
		var out := 0
		for _i in 20 * 60:
			spawner.call(&"tick", 1.0 / 60.0)
			# Every appearance and disappearance must happen out of view.
			var view: Rect2 = spawner.call(&"view_rect")
			for k in live.size():
				var a: Animal = live[k]
				if a.visible and a.cell_seen(a.current_cell, view):
					seen_frames += 1
				if a.visible != was[k]:
					was[k] = a.visible
					flips += 1
					if a.cell_seen(a.current_cell, view):
						flips_seen += 1
		for a in live:
			if a.is_out():
				out += 1
		row += " %02d:%d" % [h, out]
		if out > best:
			best = out
			best_hour = h
	print(row)
	root.canvas_transform = saved_xf
	print("appear/vanish: %d, of them in view: %d; animal-frames in view: %d (watching %s)"
			% [flips, flips_seen, seen_frames, watched.home_cell])
	if flips_seen > 0:
		push_error("preview_fauna: an animal appeared or vanished on screen.")
	clock.call(&"set_time", (best_hour + 0.5) / 24.0)
	for _i in 20 * 60:
		spawner.call(&"tick", 1.0 / 60.0)
	# The underground case: everyone hidden, the whole herd's frame.
	clock.call(&"set_time", 12.5 / 24.0)
	for _i in 30 * 60:
		spawner.call(&"tick", 1.0 / 60.0)
	var t0 := Time.get_ticks_usec()
	for _i in 600:
		spawner.call(&"tick", 1.0 / 60.0)
	print("tick at noon (all underground): %.1f us/frame"
			% (float(Time.get_ticks_usec() - t0) / 600.0))
	clock.call(&"set_time", (best_hour + 0.5) / 24.0)
	for _i in 20 * 60:
		spawner.call(&"tick", 1.0 / 60.0)


func _pick_dirs() -> Array[Vector2i]:
	var pf := root.get_tree().get_first_node_in_group(&"pathfinder") as Pathfinder
	var out: Array[Vector2i] = []
	var at: Vector2i = _animal.current_cell
	for d: Vector2i in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]:
		if pf.grid().can_transition(at, at + d):
			out.append(d)
			out.append(-d)
	return out


func _finish() -> void:
	if _strip.size() < 2:
		push_error("preview_fauna: the strip has %d frame(s)." % _strip.size())
		quit(1)
		return
	var w := CROP.x
	var cols: int = mini(_strip.size(), 12)
	var rows: int = int(ceil(float(_strip.size()) / cols))
	var sheet := Image.create_empty(cols * w, rows * CROP.y, false, Image.FORMAT_RGBA8)
	for i in _strip.size():
		sheet.blit_rect(_strip[i], Rect2i(Vector2i.ZERO, CROP),
				Vector2i((i % cols) * w, (i / cols) * CROP.y))
	_save(sheet, "strip")
	print("strip: %d frames" % _strip.size())
	quit(0)


func _aim() -> void:
	_cam.make_current()
	# The node sits at the altitude-0 sort point; the art is lifted by its
	# altitude through the sprite offset. Aim once at the ground under the home
	# cell and never move: the strip then shows the animal moving over a still
	# map, which is what would expose art sliding against the ground.
	if _view == Vector2.INF:
		var s := _animal.get_node(^"Sprite2D") as Sprite2D
		var lift: float = s.offset.y - (_animal.get(&"_sprite_frame_offset") as Vector2).y
		_view = _animal.global_position + Vector2(0.0, lift)
	_cam.global_position = _view


func _grab_world() -> Image:
	return root.get_texture().get_image()


## Crop around the animal in logical pixels, from a physical-pixel capture.
func _crop(img: Image) -> Image:
	var scale: int = maxi(1, int(round(float(img.get_width()) / float(root.content_scale_size.x)))) \
			if root.content_scale_size.x > 0 else 1
	var screen: Vector2 = Vector2(root.content_scale_size) * 0.5 * float(scale)
	var big := img.get_region(Rect2i(Vector2i(screen) - CROP * scale / 2, CROP * scale))
	big.resize(CROP.x, CROP.y, Image.INTERPOLATE_NEAREST)
	return big


func _save(img: Image, name: String) -> void:
	var path := ProjectSettings.globalize_path("%sfauna_%s.png" % [_out, name])
	var big := img.duplicate() as Image
	if name == "strip":
		big.resize(img.get_width() * UPSCALE, img.get_height() * UPSCALE, Image.INTERPOLATE_NEAREST)
	big.save_png(path)
	print("wrote %s" % path)


func _strip_atmosphere() -> void:
	for path: String in ["TitleIntro", "RainLayer", "PostProcessLayer", "HUD",
			"FireAuraLayer", "PauseMenu", "FieldJournal", "BackgroundLayer"]:
		var n := _map.find_child(path, false, false)
		if n != null:
			n.set("visible", false)
	for path: String in ["DayNightController", "AltitudeFogController"]:
		var n := _map.find_child(path, false, false)
		if n != null:
			n.free()
	for node in _map.find_children("*", "CanvasModulate", true, false):
		(node as CanvasModulate).color = Color.WHITE
	for node in _map.find_children("*", "TileMapLayer", true, false):
		(node as TileMapLayer).modulate = Color.WHITE


func _find_camera(node: Node) -> Camera2D:
	if node is Camera2D and (node as Camera2D).is_current():
		return node as Camera2D
	for child in node.get_children():
		var found := _find_camera(child)
		if found != null:
			return found
	return null
