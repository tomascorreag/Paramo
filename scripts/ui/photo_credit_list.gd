class_name PhotoCreditList
extends ScrollContainer

## The rows of the pause menu's photo credits: each photograph small, who took it, and links
## to the original and to its licence.
##
## Made for any number of photographs. Only as many rows exist as fit in the window plus one,
## and scrolling hands the ones that leave to the photographs that come in, so a thousand cost
## what four do. The preview is the shipped photograph itself (PhotoData loads it when asked):
## no thumbnails in the build, and in memory only the rows' own.

## From one row's top to the next.
const ROW: int = 36
const PREVIEW: int = 32
## The paper round a preview.
const _PAPER: int = 1
const _GAP: int = 5
## A preview's side, in lengths of the animal in it.
const _ROUND_ANIMAL: float = 1.4
## Between the rows and the scrollbar.
const _BAR_GAP: int = 4

var _photos: Array[PhotoData] = []
var _sheet: Control
var _rows: Array[Row] = []


func _init() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_sheet = Control.new()
	_sheet.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sheet.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_sheet)
	get_v_scroll_bar().value_changed.connect(func(_to: float) -> void: _place())
	resized.connect(_place)
	_sheet.resized.connect(_place)


## List `photos` from the top. An empty list lets go of every picture.
func show_photos(photos: Array[PhotoData]) -> void:
	_photos = photos
	for row: Row in _rows:
		row.index = -1
	_sheet.custom_minimum_size.y = photos.size() * ROW
	scroll_vertical = 0
	_place()


# Row k of the pool always holds an index that is k modulo the pool's size, so scrolling by
# one photograph refills one row and leaves the others alone.
func _place() -> void:
	var fit: int = ceili(size.y / float(ROW)) + 1
	while _rows.size() < fit:
		var row := Row.new()
		_rows.append(row)
		_sheet.add_child(row)
	var first: int = floori(scroll_vertical / float(ROW))
	for i in range(first, first + _rows.size()):
		var row := _rows[i % _rows.size()]
		row.size = Vector2(_sheet.size.x - _BAR_GAP, PREVIEW)
		if row.index == i:
			continue
		row.index = i
		row.position = Vector2(0, i * ROW)
		row.fill(_photos[i] if i < _photos.size() else null)


## The part of `photo` its preview shows, in its pixels: all of a square one, and of a camera
## trap's a square close round the animal, which the polaroid's own cut leaves a speck here.
static func preview_of(photo: PhotoData) -> Rect2:
	var whole: Vector2 = photo.texture.get_size()
	var trap := photo as TrapPhotoData
	if trap == null:
		return Rect2(Vector2.ZERO, whole)
	var animal := Rect2(trap.subject.position * whole, trap.subject.size * whole)
	var side: float = minf(maxf(animal.size.x, animal.size.y) * _ROUND_ANIMAL, whole.y)
	var at := animal.get_center() - Vector2(side, side) * 0.5
	return Rect2(at.clamp(Vector2.ZERO, whole - Vector2(side, side)), Vector2(side, side))


class Row:
	extends Control

	var index: int = -1
	var _cut := AtlasTexture.new()
	var _author: Label
	var _source: LinkButton
	var _licence: LinkButton

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_PASS
		var paper := ColorRect.new()
		paper.color = Palette.TEXT
		paper.size = Vector2(PREVIEW, PREVIEW)
		paper.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(paper)
		var preview := TextureRect.new()
		preview.texture = _cut
		preview.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		preview.position = Vector2(_PAPER, _PAPER)
		preview.size = paper.size - Vector2(_PAPER, _PAPER) * 2.0
		preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(preview)
		var text := VBoxContainer.new()
		text.set_anchors_preset(Control.PRESET_FULL_RECT)
		text.offset_left = PREVIEW + _GAP
		text.alignment = BoxContainer.ALIGNMENT_CENTER
		text.add_theme_constant_override(&"separation", 1)
		text.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(text)
		_author = Label.new()
		_author.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		_author.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_author.max_lines_visible = 2
		_author.add_theme_constant_override(&"line_spacing", 0)
		text.add_child(_author)
		var links := HBoxContainer.new()
		links.add_theme_constant_override(&"separation", 8)
		links.mouse_filter = Control.MOUSE_FILTER_IGNORE
		text.add_child(links)
		_source = _link(links)
		_licence = _link(links)

	func _link(into: Control) -> LinkButton:
		var link := LinkButton.new()
		link.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		link.underline = LinkButton.UNDERLINE_MODE_ON_HOVER
		link.focus_mode = Control.FOCUS_NONE
		into.add_child(link)
		return link

	func fill(photo: PhotoData) -> void:
		visible = photo != null
		_cut.atlas = photo.texture if photo != null else null
		if photo == null:
			return
		_cut.region = PhotoCreditList.preview_of(photo)
		_author.text = photo.credit.author
		_source.text = photo.credit.source
		_source.uri = photo.credit.source_url
		_licence.text = photo.credit.licence
		_licence.uri = photo.credit.licence_url()
