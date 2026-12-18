@tool
class_name JournalSpeciesPlate
extends Control

## One species' PAGE in the journal's bitacora spread — everything the book
## knows about it on one sheet. The spread shows two of these, one per page.
##
##                                     <- one block of paper (rows 0-7)
##     Frailejón                       <- common name, Workbench 16 (8-23)
##     Espeletia grandiflora           <- binomial, one Tiny5 line   (24-31)
##        [0] [1] [2] [3]              <- the four growth stages, one row,
##                                        each centred in rows 32-63
##     ┌─────────┬─────────┐
##     │ ╔═════╗ │ • Mide..│           <- four QUADRANTS, 60 or 56 x 64: the game
##     │ ║photo║ │ • 3450..│              facts, the pressed sheet, the field
##     │ ╚═════╝ │         │              photograph, and ONE field note. Which
##     ├─────────┼─────────┤              goes where is drawn per species —
##     │ Its pith│ ╔═════╗ │              `arrangement()` — so no two pages
##     │ stores..│ ║photo║ │              are pasted up alike.
##     │         │ ╚═════╝ │           (rows 64-127 and 136-199, then a
##     └─────────┴─────────┘            13-row foot)
##
## THE GRID. The page warp moves the page in horizontal blocks, and a run of ink
## that crosses a block seam it did not have to gets sheared. This spread sets
## its 8-row data lines (Tiny5 in tiny5_8_tight, -1 row of line spacing) one
## to a block, so `block_px` is 8, and FieldJournal sets each page's
## `row_block_px` from the spread it shows (the run spread keeps 18).
## Everything is drawn or a child TextureRect, nothing is a Label: a Label's
## line box does not respect the grid.
##
## THE NAME is Workbench at 16 (`name_font`), charged its MEASURED ink, read
## off the bake's glyph images (`glyph_ink_rows`), and drawn so that ink starts
## on `name_top_px` = 8: at most 16 rows, two blocks. The binomial is one line
## right under it.
##
## THE GROWTH STAGES are packed by their INK (the sprites carry a lot of
## transparent margin), centred across the page, and each centred DOWN on one
## shared line (`stage_ink_tops`). They are the one thing here not held to the
## fewest seams: a sprite may cross one more. Inked, as on the shop row.
##
## THE QUADRANTS. Two columns whose left edges (`col_left_px`) are shared by the
## text and by the polaroids' paper, the tape hanging outside, and two rows with
## a blank block between them. Each of the four holds one thing: the game facts
## (`Kind.FACTS`), the herbarium sheet (`Kind.SHEET`), the field photograph
## (`Kind.FIELD`) and the field note
## (`Kind.NOTE`). A quadrant is 64 rows, down to the foot of the polaroid's paper, and eight
## text lines. The arrangement is one of 12: the NOTE is
## always on the bottom row (a caption goes under the pictures), and the other
## three take the rest in any order, picked by a hash of the species id.
##
## THE PHOTOS ARE POLAROIDS, AND THEY ARE NOT DRAWN IN THE PAGE. The page's
## content is a 157x231 SubViewport at one texel per logical pixel, so a
## picture drawn inside it is pixel art by construction. Each photograph (the
## GBIF CC0 herbarium sheet and the iNaturalist CC0 field photo, kept at their
## 256x256 bake by scripts/tools/bake_flora_photos.gd) is instead handed to a
## JournalPhotoFloat this plate owns: a linear-filtered TextureRect OVER the
## book at window resolution, bent to the page by photo_warp.gdshader with the
## page's own curves. A second float on top of each carries the polaroid frame
## (PolaroidFrame44.png, 58x67 at 1:1, nearest-filtered, the 44x44 photograph
## in its window at (7, 7)). This plate keeps the GEOMETRY (`frame_rects()`,
## `photo_rects()`) and the floats render it. The polaroids are not ink, so
## they are EXEMPT from the rendered-palette audit.
##
## THE GAME FACTS ARE BULLETED PHRASES, NOT "label: value" PAIRS ("Suelo seco",
## "Crece rápido"), sentence-cased here over lowercase CSV chrome, and words,
## not numbers: `water_affinity` 0.005 and `growth_chance` 0.01 are tuning
## values in units nothing shows, bucketed at thresholds set from the authored
## range (dev-notes/flora.md, "Bitácora"). The altitude band is turned back
## into metres with h ≈ (m − 3000)/37.5. No price: this is a notebook page. A
## species on every mountain says so in one phrase instead of listing three.
##
## ONE FIELD NOTE, ROTATING. A species has 2-3 researched facts (`fact_keys`)
## and the page prints one; which one is `fact_index`, and FieldJournal advances
## it every time the page is shown. It word-wraps (`wrap_lines`, which keeps a
## number with its unit) in its quadrant, and
## tests/test_journal_bitacora.gd measures every fact's wrapped height in both
## locales against the quadrant's lines.

## What a quadrant holds.
enum Kind { FACTS, SHEET, FIELD, NOTE }

## Which spread this section belongs to. FieldJournal.show_spread flips
## visibility on every section by this tag.
@export var spread: StringName = &"bitacora"

## Every mountain the game can draw, so "grows in" can list the ones this
## species is on. The three resources/ecosystems/*.tres.
@export var ecosystems: Array[EcosystemProfile] = []:
	set(value):
		ecosystems = value
		queue_redraw()

@export_group("Type")
## The data face — Tiny5, at `font_size` for everything but the name. Null
## falls back to the theme's Label font.
@export var font: Font = null:
	set(value):
		font = value
		_relayout()

## The heading face, as on every other journal title. Null falls back to `font`.
@export var name_font: Font = null:
	set(value):
		name_font = value
		_relayout()

## Size of the common name. Workbench at 16 (its 8 px bake doubled) inks at
## most 16 rows, two blocks.
@export var name_font_size: int = 16:
	set(value):
		name_font_size = value
		_relayout()

## Size of the data lines. 8 in tiny5_8_tight is an 8-row line box, one per
## block.
@export var font_size: int = 8:
	set(value):
		font_size = value
		_relayout()

@export var text_color: Color = Palette.P06:
	set(value):
		text_color = value
		queue_redraw()

## The polaroid frame around each photograph, drawn at 1:1 over the book.
@export var frame_texture: Texture2D = preload("res://assets/sprites/UX/Panels/PolaroidFrame44.png"):
	set(value):
		frame_texture = value
		_relayout()

## Where the photograph sits inside the frame sprite, and how big it is.
## Measured on PolaroidFrame44.png (58x67, cut from the 68x79 PolaroidFrame by
## dropping ten window columns, ten window rows and two foot rows): a
## 3-texel border from (4, 4), the window at (7, 7), 44x44, then a 13-row
## foot; the tape corners overhang.
@export var frame_window_px: Rect2i = Rect2i(7, 7, 44, 44):
	set(value):
		frame_window_px = value
		_relayout()

@export_group("Layout")
## The warp quantisation this spread asks its page for: one 8-row text line a
## block. FieldJournal sets each page's `row_block_px` from the sections it
## shows, so the run spread keeps its own 18.
@export var block_px: int = 8:
	set(value):
		block_px = value
		_relayout()

## Top row of the common name's INK: one block of paper above it.
@export var name_top_px: int = 8:
	set(value):
		name_top_px = value
		_relayout()

## Line-box top of the binomial: the block right under the name's two.
@export var subtitle_top_px: int = 24:
	set(value):
		subtitle_top_px = value
		_relayout()

## Columns between one stage's ink and the next's.
@export var stage_gap_px: int = 4:
	set(value):
		stage_gap_px = value
		_relayout()

## Row the growth stages are centred on, when the tallest leaves its foot gap.
@export var stage_line_px: int = 50:
	set(value):
		stage_line_px = value
		_relayout()

## Least paper between the tallest stage's ink and the quadrants' top.
@export var stage_foot_gap_px: int = 5:
	set(value):
		stage_foot_gap_px = value
		_relayout()

## Top of the quadrants, and the foot of the stages' band, which runs from
## the binomial's foot (32) to here: 32 rows for at most 24 of ink.
@export var quadrants_top_px: int = 64:
	set(value):
		quadrants_top_px = value
		_relayout()

## Height of a quadrant row: eight blocks, eight text lines, and a
## polaroid's paper down to its last row; its tape hangs 3 rows into the gap.
@export var quadrant_rows_px: int = 64:
	set(value):
		quadrant_rows_px = value
		_relayout()

## Paper between the two quadrant rows: one block, which is also the gap from a
## polaroid's foot to the text under it. The rows end on 200, a 13-row foot on the 213-row page.
@export var row_gap_px: int = 8:
	set(value):
		row_gap_px = value
		_relayout()

## Left edge of each column, shared by its text and by the visible paper of its
## polaroid. Both on the warp's column grid, or a line's glyphs shear. The inner
## margin is the narrower one, so the pages differ: this is the LEFT page's, and
## the scene sets the right plate to (20, 84).
@export var col_left_px: Vector2i = Vector2i(24, 88):
	set(value):
		col_left_px = value
		_relayout()

## Width text wraps in, (left, right) column. The left one ends 4 columns short
## of the right one's edge.
@export var col_width_px: Vector2i = Vector2i(60, 56):
	set(value):
		col_width_px = value
		_relayout()

## Columns of the frame sprite left of its paper: only tape reaches into them,
## so the frame is drawn this far left of its column.
@export var frame_paper_left_px: int = 4:
	set(value):
		frame_paper_left_px = value
		_relayout()

@export_group("Ink")
## Applied to the growth stages. Shared, not duplicated: nothing here fades per
## entry, so one material serves the page. The photos do NOT take it.
@export var ink_material: ShaderMaterial = null:
	set(value):
		ink_material = value
		_relayout()

## Marks each game fact; wrapped lines hang under the text, not the bullet.
const _BULLET: String = "•"

## Real elevation from a placement half-step: dev-notes/flora.md, "Altitude".
const _M_PER_STEP: float = 37.5
const _M_AT_ZERO: float = 3000.0
const _M_ROUND: int = 50

## Bucket thresholds, set from the authored ranges of the eight species.
const _TRAMPLE_STURDY_FROM: float = 0.7
const _TRAMPLE_TOUGH_FROM: float = 1.6
const _GROWTH_STEADY_FROM: float = 0.025
const _GROWTH_FAST_FROM: float = 0.05

var _data: PlantObjectData = null
## Which of `fact_keys` prints; FieldJournal advances it per showing.
var fact_index: int = 0
## Print nothing at all (the facing page of an odd last species).
var _blank: bool = false
var _stage_rects: Array[TextureRect] = []
## The photographs and, above each, its polaroid frame, all floating over the
## book (see the header): [sheet, sheet frame, field, field frame]. Created on
## first use and parented to BookArt, the page container's grandparent — the
## same home as the shop tooltip, and for the same reason: above the paper.
var _floats: Array[JournalPhotoFloat] = []


func _ready() -> void:
	# Ink on paper takes no input, and the page's SubViewport sets
	# gui_disable_input anyway.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# The floats live outside this node's subtree, so they have to be told.
	# Re-placed, not only shown: FieldJournal sets the page's warp block for
	# this spread just before flipping visibility, and the floats copy it.
	visibility_changed.connect(_on_visibility_changed)
	tree_exiting.connect(_drop_floats)
	_relayout()


## The floating photographs, in `photos()` order. For the tests.
func photo_floats() -> Array[JournalPhotoFloat]:
	var out: Array[JournalPhotoFloat] = []
	for i: int in _floats.size():
		if i % 2 == 0 and is_instance_valid(_floats[i]):
			out.append(_floats[i])
	return out


## The floating polaroid frames, in `photos()` order.
func frame_floats() -> Array[JournalPhotoFloat]:
	var out: Array[JournalPhotoFloat] = []
	for i: int in _floats.size():
		if i % 2 == 1 and is_instance_valid(_floats[i]):
			out.append(_floats[i])
	return out


# The page container this plate is drawn into (Content -> SubViewport -> PageWarp)
# and the node the floats hang under (Pages -> BookArt).
func _page() -> PageWarp:
	var content := get_parent()
	if content == null or content.get_parent() == null:
		return null
	return content.get_parent().get_parent() as PageWarp


func _float_host() -> Control:
	var page := _page()
	if page == null or page.get_parent() == null:
		return null
	return page.get_parent().get_parent() as Control


func _on_visibility_changed() -> void:
	if is_visible_in_tree():
		_place_floats()
	else:
		_sync_floats()


func _sync_floats() -> void:
	var on: bool = is_visible_in_tree() and _data != null
	for f: JournalPhotoFloat in _floats:
		if is_instance_valid(f):
			f.visible = on and f.texture != null


# queue_free only: this fires from tree_exiting, when the parent may be in the
# middle of removing children and remove_child is refused.
func _drop_floats() -> void:
	for f: JournalPhotoFloat in _floats:
		if is_instance_valid(f):
			f.queue_free()
	_floats.clear()


## Show one species, printing its `fact_keys[index]`. Null is `set_blank`.
func set_species(data: PlantObjectData, index: int = 0) -> void:
	_data = data
	_blank = data == null
	fact_index = maxi(0, index)
	_relayout()


## Print nothing at all — the right page when the book has an odd number of
## species to show.
func set_blank() -> void:
	set_species(null)


func species() -> PlantObjectData:
	return _data


func is_empty() -> bool:
	return _data == null


## Rows the common name is charged: the whole blocks its line box needs
## (one) — JournalTitle's arithmetic, without a rule.
func name_row_px() -> int:
	return JournalTitle.row_px(active_name_font(), name_font_size, block_px, false)


func active_name_font() -> Font:
	return name_font if name_font != null else active_font()


## The common name as printed: translated, then cased like every other
## journal heading (JournalTitle.cased — "Frailejón", "Frailejon Motoso").
## The key itself stays lowercase; the shop tooltip and the discovery toast
## print it as authored.
func name_text() -> String:
	return JournalTitle.cased(tr(String(_data.name_key))) if _data != null else ""


## Height of one data line's box (8 for tiny5_8_tight at 8).
func line_px() -> int:
	var f := active_font()
	return int(ceilf(f.get_height(font_size))) if f != null else font_size


func active_font() -> Font:
	return font if font != null else get_theme_font(&"font", &"Label")


# --- the quadrants ------------------------------------------------------------

## Quadrant `q` (0 top-left, 1 top-right, 2 bottom-left, 3 bottom-right) in
## this node's local space: its column's text width by one quadrant row. The
## polaroid's tape overhangs it sideways.
func quadrant_rect(q: int) -> Rect2i:
	return Rect2i(col_left_px[q % 2],
			quadrants_top_px + (q / 2) * (quadrant_rows_px + row_gap_px),
			col_width_px[q % 2], quadrant_rows_px)


## What each quadrant holds, indexed by quadrant: the note on the bottom row,
## the other three kinds in one of their six orders over the rest — 12
## arrangements, drawn from the species id. Deterministic, so a page is
## pasted up the same way every time it is opened and in every test.
func arrangement() -> Array[Kind]:
	var kinds: Array[Kind] = [Kind.FACTS, Kind.SHEET, Kind.FIELD]
	if _data == null:
		return [Kind.FACTS, Kind.SHEET, Kind.FIELD, Kind.NOTE]
	var n: int = absi(hash(String(_data.id))) % 12
	var note_q: int = 2 + n % 2
	# Lehmer code: the rest, mod 6, decoded digit by digit into an order of
	# the three other kinds.
	n /= 2
	var order: Array[Kind] = []
	for radix: int in [2, 1]:
		order.append(kinds.pop_at(n / radix))
		n %= radix
	order.append(kinds[0])
	var out: Array[Kind] = []
	for q: int in 4:
		out.append(Kind.NOTE if q == note_q else order.pop_front())
	return out


## The quadrant holding `kind`.
func quadrant_of(kind: Kind) -> int:
	return arrangement().find(kind)


## Line-box top of the first text line in quadrant `q`: the first line
## top at or under the quadrant's top, so every line nests in its block.
func text_top_px(q: int) -> int:
	var line: int = maxi(1, line_px())
	var top: int = quadrant_rect(q).position.y
	return int(ceilf(float(top) / float(line))) * line


## Whole lines a text quadrant may fill between its first line top and its foot.
func text_lines_max(q: int) -> int:
	return (quadrant_rect(q).end.y - text_top_px(q)) / maxi(1, line_px())


## Left edge of a quadrant's text: its column's edge, snapped up to the warp's
## column grid. The warp steps every `col_block_px` columns from the page's
## x = 0; a line that starts off that grid shears letters by a row (measured:
## "tall" and "4000" lifted a texel mid-word at a start of 11).
func text_left_px(q: int) -> int:
	return _on_col_grid(quadrant_rect(q).position.x)


## The warp's column step, from the page this plate is printed on (4 on both
## pages); 4 when the plate is not inside a page (tests, the editor).
func col_grid_px() -> int:
	var page := _page()
	if page != null and page.col_block_px > 0.0:
		return int(page.col_block_px)
	return 4


func _on_col_grid(x: int) -> int:
	var g: int = maxi(1, col_grid_px())
	return int(ceilf(float(x) / float(g))) * g


## Width a phrase or note line may wrap in inside quadrant `q`.
func text_width_px(q: int) -> int:
	return quadrant_rect(q).end.x - text_left_px(q)


## Columns from a fact's bullet to its text: the bullet's advance plus one
## column, rounded up to the warp's column grid so the text after it still
## starts on it. Not the bullet plus a space: that snaps to 8 and costs every
## line 4 columns (measured: chusquea's facts went to 9 lines).
func bullet_hang_px() -> int:
	var f := active_font()
	if f == null:
		return 0
	return _on_col_grid(int(ceilf(f.get_string_size(_BULLET,
			HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x)) + 1)


## Width a fact's text wraps in, right of its bullet.
func fact_width_px(q: int) -> int:
	return text_width_px(q) - bullet_hang_px()


## The photographs this page has, in float order: the herbarium sheet, then
## the field photo. Null slots are skipped, so a species with one picture has
## one polaroid and an empty quadrant.
func photos() -> Array[Texture2D]:
	var out: Array[Texture2D] = []
	if _data == null:
		return out
	for tex: Texture2D in [_data.photo, _data.photo_live]:
		if tex != null:
			out.append(tex)
	return out


## The quadrant each of `photos()` is pasted in.
func photo_quadrants() -> Array[int]:
	var out: Array[int] = []
	if _data == null:
		return out
	if _data.photo != null:
		out.append(quadrant_of(Kind.SHEET))
	if _data.photo_live != null:
		out.append(quadrant_of(Kind.FIELD))
	return out


## Where each polaroid frame is printed, in this node's local space: its paper's
## left edge on the column's, its top the quadrant's.
func frame_rects() -> Array[Rect2i]:
	var out: Array[Rect2i] = []
	if frame_texture == null:
		return out
	var fsz := Vector2i(frame_texture.get_size())
	for q: int in photo_quadrants():
		var r := quadrant_rect(q)
		out.append(Rect2i(r.position.x - frame_paper_left_px,
				r.position.y, fsz.x, fsz.y))
	return out


## Where each photograph is printed — its frame's window — in this node's
## local space. For the palette audit's exemption and the tests.
func photo_rects() -> Array[Rect2i]:
	var out: Array[Rect2i] = []
	for fr: Rect2i in frame_rects():
		out.append(Rect2i(fr.position + frame_window_px.position, frame_window_px.size))
	return out


# --- what the page says --------------------------------------------------------

## The centred lines at the head of the page, with the size each is set at.
func text_lines() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _blank:
		return out
	out.append({"text": name_text(), "size": name_font_size, "font": active_name_font()})
	out.append({"text": _data.scientific_name, "size": font_size})
	return out


## The game facts, one phrase each, in print order. Empty with no species.
func fact_lines() -> PackedStringArray:
	var out := PackedStringArray()
	if _data == null:
		return out
	# Sentence case, put on here: the CSV keeps its phrases lowercase like the
	# rest of the chrome, and a notebook line starts with a capital ("Llega a
	# 3 m"). The field notes are authored in sentence case already.
	out.append(_sentence(_height_text()))
	out.append(_sentence(_altitude_text()))
	out.append(_sentence(tr(_water_key())))
	out.append(_sentence(tr(_trample_key())))
	out.append(_sentence(tr(_growth_key())))
	var where := _where_text()
	if not where.is_empty():
		out.append(_sentence(where))
	return out


static func _sentence(text: String) -> String:
	return text.substr(0, 1).to_upper() + text.substr(1) if not text.is_empty() else text


## The field note printed this time, or "" with no species / no facts.
func note_text() -> String:
	if _data == null or _data.fact_keys.is_empty():
		return ""
	return tr(_data.fact_keys[fact_index % _data.fact_keys.size()])


## Every field note the species has, for the tests to measure all of them.
func all_note_texts() -> PackedStringArray:
	var out := PackedStringArray()
	if _data == null:
		return out
	for key: String in _data.fact_keys:
		if not key.is_empty():
			out.append(tr(key))
	return out


func _height_text() -> String:
	# "3 m" not "3.0 m": the table these come from prints whole and half metres.
	var h: float = _data.height_m
	var s: String = str(int(h)) if is_equal_approx(h, floorf(h)) else "%.1f" % h
	return tr("JOURNAL_VAL_HEIGHT").format([s])


func _altitude_text() -> String:
	var band: Vector2i = _data.altitude_band
	return tr("JOURNAL_VAL_ALTITUDE").format([_metres(band.x), _metres(band.y)])


static func _metres(step: int) -> int:
	var m: float = _M_AT_ZERO + float(step) * _M_PER_STEP
	return int(roundf(m / float(_M_ROUND))) * _M_ROUND


func _water_key() -> String:
	var a: float = _data.water_affinity
	if a > 0.0:
		return "JOURNAL_VAL_WATER_NEAR"
	if a < 0.0:
		return "JOURNAL_VAL_WATER_DRY"
	return "JOURNAL_VAL_WATER_ANY"


func _trample_key() -> String:
	var r: float = _data.trample_resistance
	if r >= _TRAMPLE_TOUGH_FROM:
		return "JOURNAL_VAL_TRAMPLE_TOUGH"
	if r >= _TRAMPLE_STURDY_FROM:
		return "JOURNAL_VAL_TRAMPLE_STURDY"
	return "JOURNAL_VAL_TRAMPLE_FRAGILE"


func _growth_key() -> String:
	var g: float = _data.growth_chance
	if g >= _GROWTH_FAST_FROM:
		return "JOURNAL_VAL_GROWTH_FAST"
	if g >= _GROWTH_STEADY_FROM:
		return "JOURNAL_VAL_GROWTH_STEADY"
	return "JOURNAL_VAL_GROWTH_SLOW"


# The mountains this species is on: every profile whose density table scales
# it above zero (a kind missing from the table never spawns there).
func _where_text() -> String:
	var names := PackedStringArray()
	for eco: EcosystemProfile in ecosystems:
		if eco == null or eco.scale_for(_data.id) <= 0.0:
			continue
		# Proper nouns: the mountains are capitalised whatever the chrome does.
		names.append(_sentence(tr(eco.display_key) if not eco.display_key.is_empty()
				else String(eco.id)))
	if names.is_empty():
		return ""
	# On every mountain the game has: one short phrase, not three names. The
	# list wrapped to three lines in Spanish and, with 8-row lines, ran the
	# facts into the note under them.
	if names.size() > 1 and names.size() == ecosystems.size():
		return tr("JOURNAL_VAL_WHERE_ALL")
	# "a, b and c": the last joiner is a word.
	var listed: String = names[0]
	if names.size() > 1:
		listed = ", ".join(names.slice(0, names.size() - 1)) \
				+ tr("JOURNAL_VAL_AND") + names[names.size() - 1]
	return tr("JOURNAL_VAL_WHERE").format([listed])


# --- layout ---------------------------------------------------------------------

## Units that never start a line: "7,6 cm" and "3 m" stay whole.
const _UNITS: PackedStringArray = ["m", "cm", "mm", "km"]


## `text` broken into lines no wider than `width`, at spaces only, and never
## between a number and its unit. Done here rather than by the text server with
## a no-break space: the web build runs another text server than the desktop,
## and this way both break the same.
func wrap_lines(text: String, width: int) -> PackedStringArray:
	var out := PackedStringArray()
	var f := active_font()
	if f == null or text.is_empty():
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
		if not line.is_empty() and f.get_string_size(longer,
				HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > float(width):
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


# Draws `text` wrapped at `width`, one `line_px()` apart, first baseline at `at`.
func _draw_wrapped(f: Font, at: Vector2, text: String, width: int) -> void:
	for line: String in wrap_lines(text, width):
		draw_string(f, at, line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, text_color)
		at.y += line_px()


## Wrapped height of one text at `width`, in whole lines.
func lines_of(text: String, width: int) -> int:
	return wrap_lines(text, width).size()


## Lines the game facts take in their quadrant, every phrase wrapped.
func facts_lines() -> int:
	var q: int = quadrant_of(Kind.FACTS)
	var n: int = 0
	for text: String in fact_lines():
		n += maxi(1, lines_of(text, fact_width_px(q)))
	return n


## Lines a note of `text` would take in the note's quadrant.
func note_lines(text: String) -> int:
	return lines_of(text, text_width_px(quadrant_of(Kind.NOTE)))


## Every run of ink this page draws, in its own local space, labelled — the
## surface the block audit and the tests check the warp contract against.
func ink_runs() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var line: int = line_px()
	if _blank:
		return out
	# The name's measured ink (its line box when the face can't say), and the
	# binomial's line box.
	var nr := name_ink_run()
	out.append({"name": "name", "top": nr.x, "height": nr.y})
	out.append({"name": "binomial", "top": subtitle_top_px, "height": line})
	var i: int = -1
	var tops := stage_ink_tops()
	for tex: Texture2D in _stage_textures():
		i += 1
		out.append({
			"name": "stage %d" % i,
			"top": tops[i],
			"height": int(JournalKnownSet.ink_rect(tex).size.y),
			"spare_seams": 1,
		})
	# Each frame as ONE run: its white body and gold corners are one shape,
	# and the photograph inside it takes the frame's phase.
	i = -1
	for fr: Rect2i in frame_rects():
		i += 1
		out.append({"name": "polaroid %d" % i, "top": fr.position.y, "height": fr.size.y})
	var q: int = quadrant_of(Kind.FACTS)
	var y: int = text_top_px(q)
	i = -1
	for text: String in fact_lines():
		i += 1
		for k: int in maxi(1, lines_of(text, fact_width_px(q))):
			out.append({"name": "fact %d" % i, "top": y, "height": line})
			y += line
	var note := note_text()
	if not note.is_empty():
		q = quadrant_of(Kind.NOTE)
		var top: int = text_top_px(q)
		for k: int in note_lines(note):
			out.append({"name": "note", "top": top + k * line, "height": line})
	return out


func _get_configuration_warnings() -> PackedStringArray:
	var out := PackedStringArray()
	for run: Dictionary in ink_runs():
		if not run_is_clean(run, block_px):
			out.append("%s inks %d rows at %d and crosses an avoidable seam"
				% [run["name"], run["height"], run["top"]])
	var tops := stage_ink_tops()
	var i: int = -1
	for tex: Texture2D in _stage_textures():
		i += 1
		var h: int = int(JournalKnownSet.ink_rect(tex).size.y)
		if tops[i] < stage_band_top_px() or tops[i] + h > quadrants_top_px:
			out.append("stage %d (%d rows) leaves its band %d-%d"
				% [i, h, stage_band_top_px(), quadrants_top_px])
	return out


## Whether one of `ink_runs` crosses no more seams than it may: the fewest its
## height forces, plus its `spare_seams` (one for a growth stage, none for type).
static func run_is_clean(run: Dictionary, block: int) -> bool:
	return JournalBlocks.spans(run["top"], run["height"], block) \
			<= JournalBlocks.min_spans(run["height"], block) + int(run.get("spare_seams", 0))


func _stage_textures() -> Array[Texture2D]:
	var out: Array[Texture2D] = []
	if _data == null:
		return out
	for tex: Texture2D in _data.variants:
		if tex != null:
			out.append(tex)
	return out


## First row of the stages' band: the binomial's foot.
func stage_band_top_px() -> int:
	return subtitle_top_px + line_px()


## Top row of each stage's INK, in print order: all four centred on ONE
## horizontal line (a seedling sits mid-row, not on the tallest plant's floor).
## The line is `stage_line_px`, raised for a tall species until its tallest
## stage stands `stage_foot_gap_px` clear of the quadrants.
##
## Deliberately NOT snapped to the warp's blocks, unlike the type: snapped, a
## stage could only sit 0-8 rows from where it was asked to, so the four
## missed each other by up to 3.5 rows. A sprite may cross one seam more than
## its height forces, which at most shifts part of it by a row.
func stage_ink_tops() -> Array[int]:
	var heights: Array[int] = []
	var tallest: int = 0
	for tex: Texture2D in _stage_textures():
		heights.append(int(JournalKnownSet.ink_rect(tex).size.y))
		tallest = maxi(tallest, heights[-1])
	# Doubled rows, so a centre can fall between two.
	var line2: int = mini(2 * stage_line_px,
			2 * (quadrants_top_px - stage_foot_gap_px) - tallest)
	var out: Array[int] = []
	for h: int in heights:
		out.append((line2 - h) / 2)
	return out


## The common name's ink as (top row, rows): `name_top_px`, and the rows the
## printed letters really ink, read off the face's glyph images. Unmeasurable
## (not a bitmap FontFile, or a glyph not in its cache) is charged the whole
## line box.
func name_ink_run() -> Vector2i:
	var rows := _name_ink_rows()
	if rows.y < rows.x:
		var nf := active_name_font()
		return Vector2i(name_top_px, int(ceilf(nf.get_height(name_font_size))) if nf != null else name_font_size)
	return Vector2i(name_top_px, rows.y - rows.x + 1)


## Baseline the name is drawn on, so its measured ink starts on `name_top_px`.
func name_baseline_px() -> int:
	var rows := _name_ink_rows()
	if rows.y < rows.x:
		var nf := active_name_font()
		return name_top_px + (int(nf.get_ascent(name_font_size)) if nf != null else name_font_size)
	return name_top_px - rows.x


# (first, last) inked row of the printed name relative to its baseline, both
# inclusive; (1, 0) when it cannot be measured.
func _name_ink_rows() -> Vector2i:
	var ff := active_name_font() as FontFile
	if ff == null or _data == null:
		return Vector2i(1, 0)
	var lo: int = 1 << 20
	var hi: int = -(1 << 20)
	var text := name_text()
	for i: int in text.length():
		if text[i] == " ":
			continue
		var r := glyph_ink_rows(ff, name_font_size, text.unicode_at(i))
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


## Left edge of each stage's INK, packed `stage_gap_px` apart and centred
## across the page as a row. For the tests.
func stage_ink_lefts() -> Array[int]:
	var out: Array[int] = []
	var widths: Array[int] = []
	var total: int = 0
	for tex: Texture2D in _stage_textures():
		var w: int = int(JournalKnownSet.ink_rect(tex).size.x)
		widths.append(w)
		total += w
	if widths.is_empty():
		return out
	total += stage_gap_px * (widths.size() - 1)
	var x: int = (int(size.x) - total) / 2
	for w: int in widths:
		out.append(x)
		x += w + stage_gap_px
	return out


# The stages are child TextureRects rather than draw_texture calls so the ink
# material applies to THEM alone — a CanvasItem's material covers everything
# the item draws, and the type must stay flat ink.
func _relayout() -> void:
	if not is_inside_tree():
		return
	for r: TextureRect in _stage_rects:
		if is_instance_valid(r):
			remove_child(r)
			r.queue_free()
	_stage_rects.clear()

	if _data != null:
		var lefts := stage_ink_lefts()
		var tops := stage_ink_tops()
		var i: int = -1
		for tex: Texture2D in _stage_textures():
			i += 1
			var r := PixelUI.make_icon_sized(tex)
			if ink_material != null:
				r.material = ink_material
			var ink := JournalKnownSet.ink_rect(tex)
			# Placed by INK: its left edge on the packed row, its top on its
			# own centred row, whole texels.
			r.position = Vector2(
				floorf(float(lefts[i]) - ink.position.x),
				floorf(float(tops[i]) - ink.position.y))
			add_child(r)
			_stage_rects.append(r)
	_place_floats()
	update_configuration_warnings()
	queue_redraw()


# Hands each photograph and its frame to their floats, creating them on first
# use — photo first, frame second, so the frame draws on top. In the editor
# (@tool) the plate has no species, so nothing is ever created there.
func _place_floats() -> void:
	if _data == null or Engine.is_editor_hint():
		_sync_floats()
		return
	var page := _page()
	var host := _float_host()
	var content := get_parent() as Control
	if page == null or host == null or content == null:
		return
	var pics := photos()
	var frames := frame_rects()
	var windows := photo_rects()
	while _floats.size() < 2 * pics.size():
		var photo := JournalPhotoFloat.new(CanvasItem.TEXTURE_FILTER_LINEAR)
		_add_float(host, photo)
		_floats.append(photo)
		var frame := JournalPhotoFloat.new(CanvasItem.TEXTURE_FILTER_NEAREST)
		frame.name = "PolaroidFloat"
		_add_float(host, frame)
		_floats.append(frame)
	for i: int in _floats.size():
		var f: JournalPhotoFloat = _floats[i]
		var p: int = i / 2
		if p >= pics.size():
			f.texture = null
			continue
		if i % 2 == 0:
			f.texture = pics[p]
			f.place(page, content, windows[p])
		else:
			f.texture = frame_texture
			f.place(page, content, frames[p])
	_sync_floats()


# Parents a float to BookArt DIRECTLY AFTER the pages and any float already
# there — never at the end. Everything authored after Pages (the fore-edge
# tabs, the page corners, the shop tooltip) is meant to draw OVER the paper
# and whatever is stuck to it; a float appended at runtime would land on top
# of them, and did: a lifted page corner showed the polaroid through it.
static func _add_float(host: Control, f: JournalPhotoFloat) -> void:
	host.add_child(f)
	var pages := host.get_node_or_null("Pages")
	if pages == null:
		return
	var slot: int = pages.get_index() + 1
	while slot < host.get_child_count() and host.get_child(slot) is JournalPhotoFloat 			and host.get_child(slot) != f:
		slot += 1
	host.move_child(f, slot)


func _draw() -> void:
	var f := active_font()
	if f == null or _blank:
		return
	var w: int = int(size.x)
	# The name, centred, its measured ink starting on name_top_px.
	var nf := active_name_font()
	draw_string(nf, Vector2(0, name_baseline_px()),
		name_text(), HORIZONTAL_ALIGNMENT_CENTER, w, name_font_size, text_color)
	_draw_centred(f, font_size, _data.scientific_name, subtitle_top_px, w)
	# The facts in their quadrant, bulleted with a hanging indent, the note in
	# its. (The polaroids are the floats'.)
	var ascent: float = f.get_ascent(font_size)
	var line: int = line_px()
	var q: int = quadrant_of(Kind.FACTS)
	var x: int = text_left_px(q)
	var hang: int = bullet_hang_px()
	var width: int = fact_width_px(q)
	var y: int = text_top_px(q)
	for text: String in fact_lines():
		draw_string(f, Vector2(x, y + ascent), _BULLET, HORIZONTAL_ALIGNMENT_LEFT, -1,
			font_size, text_color)
		_draw_wrapped(f, Vector2(x + hang, y + ascent), text, width)
		y += maxi(1, lines_of(text, width)) * line
	var note := note_text()
	if not note.is_empty():
		q = quadrant_of(Kind.NOTE)
		_draw_wrapped(f, Vector2(text_left_px(q), text_top_px(q) + ascent),
			note, text_width_px(q))


# A line centred across the page with its line box's TOP at `top`, so the
# rows it inks are the ones `ink_runs` reports.
func _draw_centred(f: Font, sz: int, text: String, top: int, width: int) -> void:
	draw_string(f, Vector2(0, top + f.get_ascent(sz)), text,
		HORIZONTAL_ALIGNMENT_CENTER, width, sz, text_color)
