@tool
extends SceneTree

# ============================================================================
# bake_trap_photos.gd — CLI tool
# ============================================================================
#
# Cuts the camera-trap photographs in assets/photos/fauna/ down to the 16:9
# frame the trap viewer shows, and writes them as PNGs under
# assets/sprites/fauna/photos/. One row of sources.csv per photograph: whose it
# is, its licence, and the crop and levels applied here. The CSV is the record
# of CHANGES that CC BY asks for, so an edit made anywhere else would break it.
#
#   crop_x, crop_y, crop_w, crop_h   source pixels. Keep the trap's info bar out.
#   white_point, gamma               levels: out = min(1, in / white_point)^gamma.
#                                    Infrared frames are dark; 1,1 = untouched.
#
# No resampling: the crop ships at source resolution and the viewer scales it.
#
# Usage:
#   godot --headless --path . --script res://scripts/tools/bake_trap_photos.gd
#   godot --headless --path . --import
#
# A NEW png gets the project's lossless default; photographs ship lossy, so copy
# the [params] of conejo_trap_0.png.import (compress/mode=1) before importing.
# Then add a TrapPhotoData for it to the species' .tres (`trap_photos`).
#
# ============================================================================

const IN_DIR: String = "res://assets/photos/fauna"
const OUT_DIR: String = "res://assets/sprites/fauna/photos"


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var f := FileAccess.open(IN_DIR + "/sources.csv", FileAccess.READ)
	if f == null:
		push_error("bake_trap_photos: no sources.csv in %s" % IN_DIR)
		quit(1)
		return
	var header := f.get_csv_line()
	var failed: int = 0
	while not f.eof_reached():
		var cells := f.get_csv_line()
		if cells.size() < header.size():
			continue
		var row: Dictionary = {}
		for i in header.size():
			row[header[i]] = cells[i]
		if not _bake(row):
			failed += 1
	quit(1 if failed > 0 else 0)


func _bake(row: Dictionary) -> bool:
	var file := String(row["file"])
	var img := Image.load_from_file(ProjectSettings.globalize_path("%s/%s" % [IN_DIR, file]))
	if img == null:
		push_error("bake_trap_photos: cannot read %s" % file)
		return false
	var crop := Rect2i(int(row["crop_x"]), int(row["crop_y"]), int(row["crop_w"]), int(row["crop_h"]))
	if not Rect2i(Vector2i.ZERO, img.get_size()).encloses(crop):
		push_error("bake_trap_photos: %s crop %s is outside %s" % [file, crop, img.get_size()])
		return false
	img = img.get_region(crop)
	img.convert(Image.FORMAT_RGB8)
	_levels(img, float(row["white_point"]), float(row["gamma"]))
	var out := "%s/%s.png" % [OUT_DIR, file.get_basename()]
	if img.save_png(ProjectSettings.globalize_path(out)) != OK:
		push_error("bake_trap_photos: cannot write %s" % out)
		return false
	print("%s  %dx%d  (%s, %s)" % [out, crop.size.x, crop.size.y, row["credit"], row["license"]])
	return true


func _levels(img: Image, white: float, gamma: float) -> void:
	var lut := PackedByteArray()
	lut.resize(256)
	for i in 256:
		lut[i] = int(roundf(255.0 * pow(minf(1.0, (i / 255.0) / white), gamma)))
	var data := img.get_data()
	for i in data.size():
		data[i] = lut[data[i]]
	img.set_data(img.get_width(), img.get_height(), false, Image.FORMAT_RGB8, data)
