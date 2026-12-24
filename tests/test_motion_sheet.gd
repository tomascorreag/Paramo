extends GutTest

# ===========================================================================
# MotionSheet + MotionSheetWalker
# ===========================================================================
# The shipped baked sheets against their source art, and a walker drawn from
# one against the artist's pixels frame by frame. A repaint that was not
# re-baked fails the first group; a change to GridWalker's position or offset
# math fails the second.

const _BAKE = preload("res://scripts/tools/bake_motion_sheet.gd")
const SHEETS: Array[String] = [
	"res://resources/fauna/conejo_motion.tres",
]

var pf: Pathfinder
var layer: TileMapLayer


func before_each() -> void:
	pf = Pathfinder.new()
	pf._grid = TileGrid.new()
	layer = TileMapLayer.new()
	var ts := TileSet.new()
	ts.tile_shape = TileSet.TILE_SHAPE_ISOMETRIC
	ts.tile_layout = TileSet.TILE_LAYOUT_DIAMOND_DOWN
	ts.tile_size = Vector2i(32, 16)
	layer.tile_set = ts
	pf.tile_map_layers = [layer] as Array[TileMapLayer]
	for x in 6:
		for y in 6:
			pf._grid._test_put(Vector2i(x, y),
					CellData.make_walkable(null, &"FLAT", Vector2i.ZERO, 0, 0))


func after_each() -> void:
	pf.free()
	layer.free()


func _source(sheet: MotionSheet) -> Image:
	var img := Image.load_from_file(ProjectSettings.globalize_path(sheet.source_path))
	img.convert(Image.FORMAT_RGBA8)
	return img


func _atlas(sheet: MotionSheet) -> Image:
	var img := sheet.texture.get_image()
	img.convert(Image.FORMAT_RGBA8)
	return img


func _cell(src: Image, sheet: MotionSheet, frame: int) -> Image:
	var fs := sheet.source_frame_size
	var cols: int = src.get_width() / fs.x
	return src.get_region(Rect2i(Vector2i((frame % cols) * fs.x, (frame / cols) * fs.y), fs))


# ---------------------------------------------------------------------------
# Baked data vs the source art
# ---------------------------------------------------------------------------

func test_every_baked_frame_rebuilds_its_source_frame_exactly() -> void:
	for path in SHEETS:
		var sheet: MotionSheet = load(path)
		var src := _source(sheet)
		var atlas := _atlas(sheet)
		for i in sheet.frame_count():
			var rebuilt := Image.create_empty(sheet.source_frame_size.x,
					sheet.source_frame_size.y, false, Image.FORMAT_RGBA8)
			rebuilt.blit_rect(atlas, Rect2i(sheet.regions[i]),
					sheet.pivot + Vector2i(sheet.roots[i]) + Vector2i(sheet.offsets[i]))
			assert_true(_BAKE.pixels_equal(rebuilt, _cell(src, sheet, sheet.source_frames[i])),
					"%s: baked frame %d differs from source frame %d — re-bake?"
					% [path, i, sheet.source_frames[i]])


func test_no_drawn_source_frame_is_lost() -> void:
	# Every frame with ink in the source exists in the atlas (unlisted standing
	# poses and closure frames are copies of listed ones).
	for path in SHEETS:
		var sheet: MotionSheet = load(path)
		var src := _source(sheet)
		var atlas := _atlas(sheet)
		var cols: int = src.get_width() / sheet.source_frame_size.x
		var rows: int = src.get_height() / sheet.source_frame_size.y
		for s in cols * rows:
			var cell := _cell(src, sheet, s)
			var used := cell.get_used_rect()
			if used.size == Vector2i.ZERO:
				continue
			var ink := cell.get_region(used)
			var found := false
			for r in sheet.regions:
				if _BAKE.pixels_equal(atlas.get_region(Rect2i(r)), ink):
					found = true
					break
			assert_true(found, "%s: source frame %d is in no baked frame" % [path, s])


func test_atlas_is_smaller_than_the_source() -> void:
	for path in SHEETS:
		var sheet: MotionSheet = load(path)
		var src := _source(sheet)
		var a := sheet.texture.get_size()
		assert_lt(a.x * a.y, src.get_width() * src.get_height() / 4,
				"%s: trimming should cut texels by well over 4x" % path)


func test_a_cell_step_is_a_whole_number_of_cycles_along_its_facing() -> void:
	var dirs := {
		GridWalker.FACING_SW: Vector2i(0, 1), GridWalker.FACING_SE: Vector2i(1, 0),
		GridWalker.FACING_NE: Vector2i(0, -1), GridWalker.FACING_NW: Vector2i(-1, 0),
	}
	for path in SHEETS:
		var w := MotionSheetWalker.new()
		w.sheet = load(path)
		w._build_tables()
		for f: int in dirs:
			var step: Vector2 = pf.cell_to_world(Vector2i(2, 2) + dirs[f]) - pf.cell_to_world(Vector2i(2, 2))
			var d: Vector2 = w.cycle_travel(f)
			if d == Vector2.ZERO:
				continue
			var cycles: float = step.length() / d.length()
			assert_almost_eq(d.normalized().dot(step.normalized()), 1.0, 0.0001,
					"%s facing %d travels %s, the cell step is %s" % [path, f, d, step])
			assert_almost_eq(cycles, roundf(cycles), 0.0001,
					"%s facing %d: %.2f cycles per cell" % [path, f, cycles])
		w.free()


# ---------------------------------------------------------------------------
# The walker draws the artist's pixels
# ---------------------------------------------------------------------------

func _walker() -> Array:
	var w := MotionSheetWalker.new()
	w.sheet = load(SHEETS[0])
	var sprite := Sprite2D.new()
	w.add_child(sprite)
	w.bind(pf, sprite)
	w.place_at(Vector2i(2, 2))
	return [w, sprite]


func test_each_hop_frame_lands_where_the_artist_drew_it() -> void:
	var pair := _walker()
	var w: MotionSheetWalker = pair[0]
	var sprite: Sprite2D = pair[1]
	var sheet: MotionSheet = w.sheet
	var from := pf.cell_to_world(Vector2i(2, 2))
	var n: int = w.walk_frames_per_dir
	var checked: Dictionary = {}
	for dir in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(-1, 0)]:
		var start: Vector2i = w.current_cell
		from = pf.cell_to_world(start)
		w.follow_path([start + dir] as Array[Vector2i])
		var f: int = GridWalker.DIR_TO_FACING[dir]
		var a: int = sheet.anim_index("hop_" + MotionSheetWalker.FACING_SUFFIX[f])
		var travel: Vector2 = sheet.anim_cycle_roots[a]
		for _i in 200:
			w.tick_movement(1.0 / 60.0)
			if not w.is_moving():
				break
			var frames: int = w.anim_frame() - w._step_anim_start
			var k: int = frames % n
			var baked: int = sheet.anim_starts[a] + k
			# Where the artist put the ink: cycle start + this frame's position in
			# the source cell relative to the pivot.
			var expected := from + float(frames / n) * travel \
					+ sheet.roots[baked] + sheet.offsets[baked]
			var drawn := w.global_position + sprite.offset
			assert_eq(drawn, expected, "dir %s frame %d" % [dir, frames])
			assert_eq(sprite.region_rect, sheet.regions[baked])
			checked[baked] = true
		assert_eq(w.current_cell, start + dir)
		assert_false(w.is_moving(), "one cell is two hops: about a second at 12 fps")
	assert_eq(checked.size(), 4 * n, "every hop frame was shown")
	w.free()


func test_a_cell_takes_two_hop_cycles() -> void:
	var pair := _walker()
	var w: MotionSheetWalker = pair[0]
	w.follow_path([Vector2i(3, 2)] as Array[Vector2i])
	var t := 0.0
	while w.is_moving() and t < 5.0:
		w.tick_movement(1.0 / 60.0)
		t += 1.0 / 60.0
	# 2 cycles x 6 frames / 12 fps = 1.0 s, plus the frame that notices.
	assert_almost_eq(t, 1.0, 0.05)
	w.free()


func test_hopping_speed_does_not_depend_on_the_tick_rate() -> void:
	# Root-driven steps end on an animation frame, not on a timer, so they carry
	# leftover time by their own rule (MotionSheetWalker._step_time_left).
	for hz: float in [60.0, 15.0, 4.0]:
		var pair := _walker()
		var w: MotionSheetWalker = pair[0]
		w.follow_path([Vector2i(3, 2), Vector2i(4, 2), Vector2i(4, 3), Vector2i(3, 3),
				Vector2i(2, 3)] as Array[Vector2i])
		var ticks: int = 0
		while w.is_moving() and ticks < 1000:
			w.tick_movement(1.0 / hz)
			ticks += 1
		# Five cells x 1.0 s.
		assert_between(float(ticks) / hz, 5.0 - 0.001, 5.0 + 1.0 / hz + 0.001, "at %d Hz" % hz)
		w.free()


func test_idle_shows_the_standing_pose() -> void:
	var pair := _walker()
	var w: MotionSheetWalker = pair[0]
	var sprite: Sprite2D = pair[1]
	for f in 4:
		w.face(f)
		var a: int = w.sheet.anim_index("idle_" + MotionSheetWalker.FACING_SUFFIX[f])
		assert_eq(sprite.region_rect, w.sheet.regions[w.sheet.anim_starts[a]])
		assert_eq(w.global_position + sprite.offset,
				pf.cell_to_world(w.current_cell) + w.sheet.offsets[w.sheet.anim_starts[a]])
	w.free()


func test_walking_then_stopping_returns_to_the_standing_pose() -> void:
	var pair := _walker()
	var w: MotionSheetWalker = pair[0]
	var sprite: Sprite2D = pair[1]
	w.follow_path([Vector2i(2, 1)] as Array[Vector2i])
	for _i in 120:
		w.tick_movement(1.0 / 60.0)
	var a: int = w.sheet.anim_index("idle_ne")
	assert_eq(w.current_cell, Vector2i(2, 1))
	assert_eq(sprite.region_rect, w.sheet.regions[w.sheet.anim_starts[a]])
	w.free()
