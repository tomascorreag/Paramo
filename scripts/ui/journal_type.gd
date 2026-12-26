class_name JournalType
extends RefCounted

## Type on the bitácora's pages: where a line may break, and which pixel rows it
## really inks. A page is warped in horizontal blocks, so both have to be exact.

## Units that never start a line: "7,6 cm" and "3 m" stay whole.
const _UNITS: PackedStringArray = ["m", "cm", "mm", "km"]


## `text` broken into lines no wider than `width`, at spaces only, and never
## between a number and its unit. Done here rather than by the text server with
## a no-break space: the web build runs another text server than the desktop,
## and this way both break the same.
static func wrap(text: String, width: int, font: Font, size: int) -> PackedStringArray:
	var out := PackedStringArray()
	if font == null or text.is_empty():
		return out
	var chunks := PackedStringArray()
	for word: String in text.split(" ", false):
		if not chunks.is_empty() and _is_unit(word) and _ends_in_number(chunks[-1]):
			chunks[-1] += " " + word
		else:
			chunks.append(word)
	var line: String = ""
	for chunk: String in chunks:
		var longer: String = chunk if line.is_empty() else line + " " + chunk
		if not line.is_empty() and font.get_string_size(longer,
				HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > float(width):
			out.append(line)
			line = chunk
		else:
			line = longer
	out.append(line)
	return out


static func _is_unit(word: String) -> bool:
	return _UNITS.has(word.rstrip(".,;:)"))


static func _ends_in_number(word: String) -> bool:
	return word.right(1).is_valid_int()


## (first, last) inked row of `text` relative to its baseline, both inclusive; (1, 0)
## when it cannot be measured.
static func ink_rows(text: String, ff: FontFile, size: int) -> Vector2i:
	if ff == null:
		return Vector2i(1, 0)
	var lo: int = 1 << 20
	var hi: int = -(1 << 20)
	for i: int in text.length():
		if text[i] == " ":
			continue
		var r := glyph_ink_rows(ff, size, text.unicode_at(i))
		if r == Vector2i(1, 0):
			# Blank glyph (punctuation is never blank in these faces) or not
			# cached: charge the line box.
			return Vector2i(1, 0)
		lo = mini(lo, r.x)
		hi = maxi(hi, r.y)
	return Vector2i(lo, hi) if hi >= lo else Vector2i(1, 0)


static var _atlas_cache: Dictionary = {}


## (first, last) row of a glyph's real ink relative to the baseline at `size`,
## both inclusive, read from the alpha of a bitmap FontFile's atlas — the bake
## pads every glyph rect, so its offset and size over-count. A fixed-size face
## drawn at an integer multiple is scaled. (1, 0) when there is nothing to read.
static func glyph_ink_rows(ff: FontFile, size: int, code: int) -> Vector2i:
	var base: int = ff.fixed_size if ff.fixed_size > 0 else size
	var scale: int = maxi(1, size / base)
	var key := Vector2i(base, 0)
	var uv: Rect2 = ff.get_glyph_uv_rect(0, key, code)
	if uv.size == Vector2.ZERO:
		return Vector2i(1, 0)
	var idx: int = ff.get_glyph_texture_idx(0, key, code)
	var ck := "%d:%d:%d" % [ff.get_instance_id(), base, idx]
	var img: Image = _atlas_cache.get(ck)
	if img == null:
		img = ff.get_texture_image(0, key, idx)
		if img == null:
			return Vector2i(1, 0)
		_atlas_cache[ck] = img
	var top: int = 1 << 20
	var bot: int = -(1 << 20)
	for y: int in int(uv.size.y):
		for x: int in int(uv.size.x):
			if img.get_pixel(int(uv.position.x) + x, int(uv.position.y) + y).a > 0.5:
				top = mini(top, y)
				bot = maxi(bot, y)
				break
	if bot < top:
		return Vector2i(1, 0)
	var off: int = int(ff.get_glyph_offset(0, key, code).y)
	return Vector2i((off + top) * scale, (off + bot + 1) * scale - 1)
