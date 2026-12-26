@tool
extends SceneTree

# ============================================================================
# bake_flora_photos.gd — CLI tool
# ============================================================================
#
# Shrinks the CC0 herbarium-sheet photographs in assets/photos/flora/ to the
# size the journal's bitacora page prints them at, and writes them as PNGs
# under assets/sprites/flora/photos/. The page prints them AS PHOTOGRAPHS —
# a polaroid stuck into the notebook — over the book at window resolution
# (JournalPhotoFloat), so the bake is 192x192: over one texture pixel per
# physical pixel of the polaroid's 44x44 logical window at 4x (1080p, 176 px). A
# larger window stretches it, which was weighed against the download
# (dev-notes/web-engine.md, "Photographs"; the JPGs are 256). The JPGs
# themselves are reference material and are excluded from the export.
#
# Two pictures per species: `<id>.png` is the herbarium sheet
# (`<id>_dry.jpg`) and `<id>_live.png` the field photograph
# (`<id>_live.jpg`). They stay photographs (decided 2026-12-16; a copy
# snapped to palette2 was tried and rejected).
#
# A species with no field photo (E. barclayana: GBIF holds twelve
# observations with images and every one is CC BY-NC) gets a DETAIL of its
# sheet as the second picture — the central half of the sheet at twice the
# magnification — so both polaroids are always on the page.
#
# The PNGs import LOSSY (compress/mode=1, quality 0.6, see the .import beside each): they
# are photographs, not pixel art, and eight lossless 256x288 PNGs would add
# ~0.8 MB to a 1.5 MB pck. A NEW species' PNG gets the project's lossless
# default — copy an existing .import beside it.
#
# Why offline: Godot's importer cannot resize, and a 640px JPEG scaled down on
# the GPU at draw time would be resampled by nearest filtering (the page's
# SubViewport is NEAREST) into aliasing noise. A 16x reduction needs an
# averaging kernel, hence LANCZOS here; the posterising is the ink ramps' job,
# not the resampler's.
#
# The sheet slot prefers `<id>_dry.jpg` (a GBIF herbarium sheet — the page is
# a field notebook and the specimen is what gets pressed into one) and falls
# back to `<id>_live.jpg`; the field slot prefers `_live` and falls back to a
# detail of `_dry`. Species are enumerated from the photo FILENAMES in the
# input directory, not from resources/objects/*.tres: those resources
# reference the baked PNGs, so loading them before the first bake fails on
# the very files this tool exists to write.
#
# Usage:
#   godot --headless --script res://scripts/tools/bake_flora_photos.gd
#   godot --headless --script res://scripts/tools/bake_flora_photos.gd -- --size 224x224
#
# Args:
#   --size <WxH>   print size (default 192x192)
#   --in  <dir>    source directory (default res://assets/photos/flora)
#   --out <dir>    output directory (default res://assets/sprites/flora/photos)
#
# The written PNGs need an import pass before anything can load() them:
#   godot --headless --import
#
# ============================================================================

const DEFAULT_IN: String = "res://assets/photos/flora"
const DEFAULT_OUT: String = "res://assets/sprites/flora/photos"
## Side fraction kept for a detail crop (0.5: the central quarter, 2x).
const DETAIL_FRACTION: float = 0.5


func _initialize() -> void:
	var size := _parse_size(ToolArgs.value("--size", "192x192"))
	var in_dir: String = ToolArgs.value("--in", DEFAULT_IN)
	var out_dir: String = ToolArgs.value("--out", DEFAULT_OUT)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))

	var failures: int = 0
	var written: int = 0
	for id: String in _species_ids(in_dir):
		# [output stem, preferred suffix, fallback suffix, detail when falling back]
		for slot: Array in [[id, "_dry.jpg", "_live.jpg", false],
				[id + "_live", "_live.jpg", "_dry.jpg", true]]:
			var src := _pick_source(in_dir, id, slot[1], slot[2])
			if src.is_empty():
				push_warning("bake_flora_photos: no photo for '%s' in %s" % [id, in_dir])
				failures += 1
				continue
			var img := Image.load_from_file(ProjectSettings.globalize_path(src))
			if img == null:
				push_error("bake_flora_photos: could not read '%s'" % src)
				failures += 1
				continue
			img.convert(Image.FORMAT_RGB8)
			var detail: bool = slot[3] and not src.ends_with(slot[1])
			if detail:
				_crop_to_centre(img, DETAIL_FRACTION)
			_crop_to_aspect(img, size)
			img.resize(size.x, size.y, Image.INTERPOLATE_LANCZOS)
			var out := "%s/%s.png" % [out_dir, slot[0]]
			var err := img.save_png(ProjectSettings.globalize_path(out))
			if err != OK:
				push_error("bake_flora_photos: could not write '%s' (%d)" % [out, err])
				failures += 1
				continue
			written += 1
			print("  %-30s %s%s -> %s  %dx%d" % [slot[0], src.get_file(),
					" (detail)" if detail else "", out.get_file(),
					size.x, size.y])
	print("bake_flora_photos: %d written, %d failed" % [written, failures])
	quit(1 if failures > 0 else 0)


# Every `<id>` with a `<id>_dry.jpg` or `<id>_live.jpg` in `in_dir`.
func _species_ids(in_dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	var dir := DirAccess.open(in_dir)
	if dir == null:
		return out
	for f: String in dir.get_files():
		for suffix: String in ["_dry.jpg", "_live.jpg"]:
			if f.ends_with(suffix):
				var id := f.trim_suffix(suffix)
				if not out.has(id):
					out.append(id)
	out.sort()
	return out


func _pick_source(in_dir: String, id: String, first: String, second: String) -> String:
	for suffix: String in [first, second]:
		var p := "%s/%s%s" % [in_dir, id, suffix]
		if FileAccess.file_exists(p):
			return p
	return ""


# Keeps the central `fraction` of each side: the sheet's specimen at twice
# the magnification, for a species with no field photo.
static func _crop_to_centre(img: Image, fraction: float) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var cw: int = maxi(1, int(roundf(float(w) * fraction)))
	var ch: int = maxi(1, int(roundf(float(h) * fraction)))
	var cropped := img.get_region(Rect2i((w - cw) / 2, (h - ch) / 2, cw, ch))
	img.copy_from(cropped)


# Centre-crops the image to the target's aspect so the resize never squashes.
static func _crop_to_aspect(img: Image, size: Vector2i) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var target: float = float(size.x) / float(size.y)
	var cw: int = w
	var ch: int = h
	if float(w) / float(h) > target:
		cw = int(roundf(float(h) * target))
	else:
		ch = int(roundf(float(w) / target))
	var x: int = (w - cw) / 2
	var y: int = (h - ch) / 2
	var cropped := img.get_region(Rect2i(x, y, cw, ch))
	img.copy_from(cropped)


static func _parse_size(s: String) -> Vector2i:
	var parts := s.to_lower().split("x")
	if parts.size() != 2:
		return Vector2i(192, 192)
	return Vector2i(maxi(1, int(parts[0])), maxi(1, int(parts[1])))
