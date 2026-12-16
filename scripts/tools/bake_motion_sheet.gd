@tool
extends SceneTree

# ============================================================================
# bake_motion_sheet.gd — CLI tool
# ============================================================================
#
# Source sheet + JSON spec → trimmed atlas PNG + MotionSheet .tres.
#
# What it does, per animation in the spec:
#   1. Trims every frame to its ink (transparent margins go).
#   2. Root motion. With `"closure": true` the LAST listed frame is the first
#      frame of the next cycle, drawn where the animal has got to: the tool
#      finds the translation that makes it pixel-identical to the first frame.
#      That translation is the cycle's root travel, exact. The closure frame is
#      then dropped (the next cycle draws it). No closure frame and no
#      `root_motion` = an in-place animation (root travel zero).
#   3. Distributes that travel over the frames: the root's progress at frame k
#      is how far the trimmed ink's centre has moved along the travel's main
#      axis, clamped to [0, 1] and never backwards, then snapped to whole
#      pixels on the travel's own direction (an 8,4 hop moves in 2,1 steps).
#      `root_fractions` in the spec overrides the guess per frame. The art is
#      unaffected either way (see below); this only decides where the shadow,
#      the y-sort and the logical position are mid-hop.
#   4. Packs the unique trimmed frames (identical pixels share one rect) into
#      one atlas with 1 px gutters.
#   5. Verifies: rebuilds every source frame, closure frames included, from the
#      baked data and compares every pixel. Exit 1 on any difference.
#
# Why the art cannot drift: a frame is drawn at root + offset, and offset was
# computed as (art position − pivot − root). Whatever root a frame gets, the
# sum is the artist's pixel. Step 5 proves it on every bake.
#
# Usage:
#   godot --headless --script res://scripts/tools/bake_motion_sheet.gd -- \
#       --spec res://assets/sprites/fauna/conejo.motion.json
#
# Then `--headless --import` once so the new PNG is loadable.
#
# Spec (JSON):
#   source        res:// path of the authored sheet
#   frame_size    [w, h] of one cell; frames are numbered row-major
#   pivot         [x, y] the ground point inside a cell, on every animation's
#                 first frame (where the feet touch; the walker's root)
#   out_texture   res:// path of the atlas PNG to write
#   out_sheet     res:// path of the MotionSheet .tres to write
#   animations    [{name, frames: [..], fps, closure?, root_motion?: [x, y],
#                   root_fractions?: [..]}]
#
# ============================================================================

const _GUTTER: int = 1


func _initialize() -> void:
	var args := _parse_args()
	if not args.has("spec"):
		push_error("bake_motion_sheet: --spec <res://...json> is required.")
		quit(1)
		return
	var ok := bake(String(args["spec"]))
	quit(0 if ok else 1)


## Bakes one spec. Returns false (with errors printed) on any failure.
static func bake(spec_path: String) -> bool:
	var spec_text := FileAccess.get_file_as_string(spec_path)
	var spec: Variant = JSON.parse_string(spec_text)
	if typeof(spec) != TYPE_DICTIONARY:
		push_error("bake_motion_sheet: could not parse '%s'." % spec_path)
		return false
	var src_path: String = spec["source"]
	var src := Image.load_from_file(ProjectSettings.globalize_path(src_path))
	if src == null:
		push_error("bake_motion_sheet: could not read '%s'." % src_path)
		return false
	src.convert(Image.FORMAT_RGBA8)
	var fs := Vector2i(int(spec["frame_size"][0]), int(spec["frame_size"][1]))
	var pivot := Vector2i(int(spec["pivot"][0]), int(spec["pivot"][1]))
	var cols: int = src.get_width() / fs.x
	print("source  %s  %dx%d, %d frames of %dx%d" % [src_path, src.get_width(),
			src.get_height(), cols * (src.get_height() / fs.y), fs.x, fs.y])

	# Unique trimmed images and the baked frame table.
	var uniques: Array[Image] = []
	var unique_keys: Dictionary = {}         # bytes+size key -> unique index
	var frame_unique: PackedInt32Array = PackedInt32Array()
	var offsets := PackedVector2Array()
	var roots := PackedVector2Array()
	var source_frames := PackedInt32Array()
	var anim_names := PackedStringArray()
	var anim_starts := PackedInt32Array()
	var anim_lengths := PackedInt32Array()
	var anim_fps := PackedFloat32Array()
	var anim_cycle_roots := PackedVector2Array()
	# Closure frames to verify: [source frame, baked frame of the cycle start, travel]
	var closures: Array = []

	for a: Dictionary in spec["animations"]:
		var name: String = a["name"]
		var frames: Array = a["frames"]
		var closure: bool = bool(a.get("closure", false))
		var cycle: Array = frames.slice(0, frames.size() - 1) if closure else frames
		if cycle.is_empty():
			push_error("bake_motion_sheet: '%s' has no frames." % name)
			return false

		var rects: Array[Rect2i] = []
		for f in cycle:
			rects.append(_ink_rect(src, int(f), fs, cols))

		var travel := Vector2i.ZERO
		if closure:
			var last: int = int(frames[frames.size() - 1])
			var r_last := _ink_rect(src, last, fs, cols)
			travel = r_last.position - rects[0].position
			if r_last.size != rects[0].size or not _same_ink(
					src, int(cycle[0]), rects[0], last, r_last, fs, cols):
				push_error("bake_motion_sheet: '%s' closure frame %d is not frame %d moved by %s. Either the cycle does not close or the spec lists the wrong frames."
						% [name, last, int(cycle[0]), travel])
				return false
			if a.has("root_motion"):
				var given := Vector2i(int(a["root_motion"][0]), int(a["root_motion"][1]))
				if given != travel:
					push_error("bake_motion_sheet: '%s' root_motion %s disagrees with the closure frame's %s."
							% [name, given, travel])
					return false
		elif a.has("root_motion"):
			travel = Vector2i(int(a["root_motion"][0]), int(a["root_motion"][1]))

		var fractions := _root_fractions(rects, travel, a.get("root_fractions", []))
		var step := _lattice_step(travel)
		var lattice_n: int = 0 if step == Vector2i.ZERO else travel.x / step.x if step.x != 0 else travel.y / step.y

		anim_names.append(name)
		anim_starts.append(offsets.size())
		anim_lengths.append(cycle.size())
		anim_fps.append(float(a.get("fps", 8.0)))
		anim_cycle_roots.append(Vector2(travel))
		var cycle_start_baked := offsets.size()

		var report := PackedStringArray()
		for k in cycle.size():
			var root := step * int(round(fractions[k] * lattice_n))
			var img := src.get_region(Rect2i(
					_cell_origin(int(cycle[k]), fs, cols) + rects[k].position, rects[k].size))
			var key := "%dx%d:%s" % [img.get_width(), img.get_height(),
					Marshalls.raw_to_base64(img.get_data())]
			if not unique_keys.has(key):
				unique_keys[key] = uniques.size()
				uniques.append(img)
			frame_unique.append(int(unique_keys[key]))
			offsets.append(Vector2(rects[k].position - pivot - root))
			roots.append(Vector2(root))
			source_frames.append(int(cycle[k]))
			report.append("%d:(%d,%d)" % [int(cycle[k]), root.x, root.y])
		if closure:
			closures.append([int(frames[frames.size() - 1]), cycle_start_baked, travel])
		print("  %-8s %d frames @ %.0f fps, cycle travel %s  roots %s"
				% [name, cycle.size(), anim_fps[anim_fps.size() - 1], travel, " ".join(report)])

	# Pack. Tallest first onto shelves; width is the smallest power of two that
	# keeps the atlas roughly square.
	var order: Array = range(uniques.size())
	order.sort_custom(func(i, j): return uniques[i].get_height() > uniques[j].get_height())
	var area: int = 0
	var widest: int = 0
	for img in uniques:
		area += (img.get_width() + _GUTTER) * (img.get_height() + _GUTTER)
		widest = maxi(widest, img.get_width() + _GUTTER)
	var atlas_w: int = 16
	while atlas_w < maxi(widest + _GUTTER, int(ceil(sqrt(float(area))))):
		atlas_w *= 2
	var placed: Array[Rect2i] = []
	placed.resize(uniques.size())
	var x: int = _GUTTER
	var y: int = _GUTTER
	var shelf_h: int = 0
	for i: int in order:
		var s := uniques[i].get_size()
		if x + s.x + _GUTTER > atlas_w:
			x = _GUTTER
			y += shelf_h + _GUTTER
			shelf_h = 0
		placed[i] = Rect2i(Vector2i(x, y), s)
		x += s.x + _GUTTER
		shelf_h = maxi(shelf_h, s.y)
	var atlas_h: int = y + shelf_h + _GUTTER
	var atlas := Image.create_empty(atlas_w, atlas_h, false, Image.FORMAT_RGBA8)
	for i in uniques.size():
		atlas.blit_rect(uniques[i], Rect2i(Vector2i.ZERO, uniques[i].get_size()),
				placed[i].position)

	var regions: Array[Rect2] = []
	for f in frame_unique.size():
		regions.append(Rect2(placed[frame_unique[f]]))

	# Verify before writing anything.
	if not _verify(src, fs, cols, pivot, atlas, regions, offsets, roots,
			source_frames, closures):
		return false

	var out_tex: String = spec["out_texture"]
	var out_sheet: String = spec["out_sheet"]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_tex.get_base_dir()))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_sheet.get_base_dir()))
	var err := atlas.save_png(ProjectSettings.globalize_path(out_tex))
	if err != OK:
		push_error("bake_motion_sheet: could not write '%s' (%s)." % [out_tex, error_string(err)])
		return false

	# The .tres is written as text: ResourceSaver would need the PNG imported
	# first to reference it, and a bake must not depend on the editor.
	var lines := PackedStringArray([
		"[gd_resource type=\"Resource\" script_class=\"MotionSheet\" format=3]",
		"",
		"[ext_resource type=\"Script\" path=\"res://scripts/data/motion_sheet.gd\" id=\"1_script\"]",
		"[ext_resource type=\"Texture2D\" path=\"%s\" id=\"2_atlas\"]" % out_tex,
		"",
		"[resource]",
		"script = ExtResource(\"1_script\")",
		"texture = ExtResource(\"2_atlas\")",
		"regions = %s" % var_to_str(regions),
		"offsets = %s" % var_to_str(offsets),
		"roots = %s" % var_to_str(roots),
		"anim_names = %s" % var_to_str(anim_names),
		"anim_starts = %s" % var_to_str(anim_starts),
		"anim_lengths = %s" % var_to_str(anim_lengths),
		"anim_fps = %s" % var_to_str(anim_fps),
		"anim_cycle_roots = %s" % var_to_str(anim_cycle_roots),
		"source_path = %s" % var_to_str(src_path),
		"source_frames = %s" % var_to_str(source_frames),
		"pivot = %s" % var_to_str(pivot),
		"source_frame_size = %s" % var_to_str(fs),
		"",
	])
	var f := FileAccess.open(out_sheet, FileAccess.WRITE)
	if f == null:
		push_error("bake_motion_sheet: could not write '%s'." % out_sheet)
		return false
	f.store_string("\n".join(lines))
	f.close()

	var src_px: int = src.get_width() * src.get_height()
	print("atlas   %s  %dx%d (%d unique of %d frames; %.1f%% of the source's texels)"
			% [out_tex, atlas_w, atlas_h, uniques.size(), regions.size(),
			100.0 * float(atlas_w * atlas_h) / float(src_px)])
	print("sheet   %s" % out_sheet)
	print("verify  every source frame rebuilt pixel-exact")
	return true


# ----------------------------------------------------------------------------

static func _cell_origin(frame: int, fs: Vector2i, cols: int) -> Vector2i:
	return Vector2i((frame % cols) * fs.x, (frame / cols) * fs.y)


## The frame's opaque bounding box, in cell coordinates.
static func _ink_rect(src: Image, frame: int, fs: Vector2i, cols: int) -> Rect2i:
	var o := _cell_origin(frame, fs, cols)
	var r := src.get_region(Rect2i(o, fs)).get_used_rect()
	if r.size == Vector2i.ZERO:
		push_warning("bake_motion_sheet: frame %d is empty." % frame)
		return Rect2i(Vector2i.ZERO, Vector2i(1, 1))
	return r


static func _same_ink(src: Image, fa: int, ra: Rect2i, fb: int, rb: Rect2i,
		fs: Vector2i, cols: int) -> bool:
	var a := src.get_region(Rect2i(_cell_origin(fa, fs, cols) + ra.position, ra.size))
	var b := src.get_region(Rect2i(_cell_origin(fb, fs, cols) + rb.position, rb.size))
	return pixels_equal(a, b)


## Same size and same pixels, where every fully transparent texel counts as the
## same texel whatever RGB it carries (editors leave colour under alpha 0).
static func pixels_equal(a: Image, b: Image) -> bool:
	if a.get_size() != b.get_size():
		return false
	var da := a.get_data()
	var db := b.get_data()
	if da == db:
		return true
	for i in range(0, da.size(), 4):
		if da[i + 3] == 0 and db[i + 3] == 0:
			continue
		if da[i] != db[i] or da[i + 1] != db[i + 1] or da[i + 2] != db[i + 2] \
				or da[i + 3] != db[i + 3]:
			return false
	return true


## Per-frame progress in [0, 1] along `travel`. See the header, step 3.
static func _root_fractions(rects: Array[Rect2i], travel: Vector2i,
		given: Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(rects.size())
	if travel == Vector2i.ZERO:
		return out
	if not given.is_empty():
		if given.size() != rects.size():
			push_warning("bake_motion_sheet: root_fractions has %d entries for %d frames; ignored."
					% [given.size(), rects.size()])
		else:
			for k in rects.size():
				out[k] = clampf(float(given[k]), 0.0, 1.0)
			return out
	var use_x: bool = absi(travel.x) >= absi(travel.y)
	var c0: float = _centre(rects[0], use_x)
	var span: float = float(travel.x if use_x else travel.y)
	var best: float = 0.0
	for k in rects.size():
		best = maxf(best, clampf((_centre(rects[k], use_x) - c0) / span, 0.0, 1.0))
		out[k] = best
	out[0] = 0.0
	return out


static func _centre(r: Rect2i, use_x: bool) -> float:
	return r.position.x + r.size.x * 0.5 if use_x else r.position.y + r.size.y * 0.5


## The smallest whole-pixel step along `travel`: travel / gcd(|x|, |y|).
static func _lattice_step(travel: Vector2i) -> Vector2i:
	var g: int = _gcd(absi(travel.x), absi(travel.y))
	return Vector2i.ZERO if g == 0 else travel / g


static func _gcd(a: int, b: int) -> int:
	while b != 0:
		var t := b
		b = a % b
		a = t
	return a


## Rebuilds every source frame (and every closure frame) from the baked data.
static func _verify(src: Image, fs: Vector2i, cols: int, pivot: Vector2i,
		atlas: Image, regions: Array[Rect2], offsets: PackedVector2Array,
		roots: PackedVector2Array, source_frames: PackedInt32Array,
		closures: Array) -> bool:
	var ok := true
	for i in regions.size():
		var at := pivot + Vector2i(roots[i]) + Vector2i(offsets[i])
		ok = _check(src, source_frames[i], fs, cols, atlas, Rect2i(regions[i]), at) and ok
	for c: Array in closures:
		var i: int = c[1]
		var at := pivot + Vector2i(c[2]) + Vector2i(offsets[i])
		ok = _check(src, int(c[0]), fs, cols, atlas, Rect2i(regions[i]), at) and ok
	return ok


static func _check(src: Image, frame: int, fs: Vector2i, cols: int,
		atlas: Image, region: Rect2i, at: Vector2i) -> bool:
	var rebuilt := Image.create_empty(fs.x, fs.y, false, Image.FORMAT_RGBA8)
	rebuilt.blit_rect(atlas, region, at)
	var original := src.get_region(Rect2i(_cell_origin(frame, fs, cols), fs))
	if not pixels_equal(rebuilt, original):
		push_error("bake_motion_sheet: source frame %d does not rebuild (drawn at %s)." % [frame, at])
		return false
	return true


func _parse_args() -> Dictionary:
	var out: Dictionary = {}
	var argv := OS.get_cmdline_user_args()
	var i := 0
	while i < argv.size():
		var a: String = argv[i]
		if a.begins_with("--"):
			var k := a.substr(2)
			if i + 1 < argv.size() and not argv[i + 1].begins_with("--"):
				out[k] = argv[i + 1]
				i += 1
			else:
				out[k] = true
		i += 1
	return out
