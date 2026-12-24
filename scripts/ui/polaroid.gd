class_name Polaroid
extends Control

## A camera-trap photograph on instant film, at any size. At CARD it is square, like the
## film, and shows the part of the picture round the animal; stretched to LARGE it shows the
## whole picture. In between it shows as much as its shape has room for, so growing one into
## the other (PolaroidLarge) uncovers the picture instead of squashing it.
##
## The strip under the picture has two texts: the date on a card, and what it is of and when
## once it is large. Who took it is on the pause menu's credits page.

const FRAME: Texture2D = preload("res://assets/sprites/UX/Panels/PolaroidFrameSimple.png")
## The paper round the picture: left, top and right, and under it.
const BORDER: float = 3.0
const STRIP: float = 15.0
const CARD := Vector2(60, 72)
## The whole 16:9 picture, which the monitor cuts at the sides.
const LARGE_PICTURE := Vector2(256, 144)
const LARGE := LARGE_PICTURE + Vector2(BORDER * 2.0, BORDER + STRIP)
## Room between the texts of a large one and the edges of its paper.
const CAPTION_INSET: float = 5.0

var photo: TrapPhotoData

# The paper's outline; pushed aside and down it is the shadow of a lifted one.
var _edge: ColorRect
var _cut := AtlasTexture.new()
var _picture: TextureRect
# What an undeveloped picture looks like.
var _milk: ColorRect
var _frame: NinePatchRect
var _date: Label
var _stamp: Label


func _init(of: TrapPhotoData = null, date_text: String = "") -> void:
	# The papers are all one colour: without an edge a pile of them is a blob.
	_edge = ColorRect.new()
	_edge.color = Palette.with_alpha(Palette.SHADOW, 0.6)
	_picture = TextureRect.new()
	_picture.texture = _cut
	_picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.position = Vector2(BORDER, BORDER)
	_milk = ColorRect.new()
	_milk.position = _picture.position
	_frame = NinePatchRect.new()
	_frame.texture = FRAME
	_frame.patch_margin_left = int(BORDER)
	_frame.patch_margin_top = int(BORDER)
	_frame.patch_margin_right = int(BORDER)
	_frame.patch_margin_bottom = int(STRIP)
	for part: Control in [_edge, _picture, _milk, _frame]:
		part.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(part)
	_date = _text(HORIZONTAL_ALIGNMENT_CENTER)
	_stamp = _text(HORIZONTAL_ALIGNMENT_CENTER)
	_date.text = date_text
	resized.connect(_lay_out)
	size = CARD
	caption_share(0.0)
	lift(0.0)
	develop(1.0)
	if of != null:
		put_in(of)


## Show `of` instead.
func put_in(of: TrapPhotoData) -> void:
	photo = of
	_cut.atlas = of.texture
	_lay_out()


func write(date_text: String, stamp: String) -> void:
	_date.text = date_text
	_stamp.text = stamp


## 0 = the date, 1 = the stamp, and nothing legible half way.
func caption_share(share: float) -> void:
	_date.modulate.a = maxf(0.0, 1.0 - share * 4.0)
	_stamp.modulate.a = maxf(0.0, share * 4.0 - 3.0)


# --- What a capture (CameraTrap.captures) says ------------------------------------

## "páramo rabbit · day 3 · 02:40", or "unidentified animal · …".
static func stamp_of(capture: Dictionary) -> String:
	return _say(&"UI_TRAP_STAMP").format([
		_say((capture["species"] as AnimalData).species.name_key
				if bool(capture["found"]) else &"UI_TRAP_UNKNOWN"),
		int(capture["day"]),
		_clock(capture),
	])


## "day 3 · 02:40", under a card.
static func date_of(capture: Dictionary) -> String:
	return _say(&"UI_TRAP_TAKEN").format([int(capture["day"]), _clock(capture)])


static func _clock(capture: Dictionary) -> String:
	var minutes: int = int(float(capture["time"]) * 24.0 * 60.0) % (24 * 60)
	return "%02d:%02d" % [minutes / 60, minutes % 60]


# tr() is not there for a static function.
static func _say(key: StringName) -> String:
	return String(TranslationServer.translate(key))


# --- Fresh from the printer (PolaroidFan) ---------------------------------------

## Off the table, 0 to 1: nearer, so larger, with its shadow falling further away.
func lift(share: float) -> void:
	scale = Vector2.ONE * (1.0 + 0.14 * share)
	_edge.position = -Vector2.ONE + Vector2(3, 5) * share


## The picture comes up out of the blank film, 0 to 1.
func develop(share: float) -> void:
	_milk.color = Palette.with_alpha(Palette.P24, 1.0 - share)
	_milk.visible = share < 1.0


# ------------------------------------------------------------------------------

## Where the picture is, inside the paper.
func picture_rect() -> Rect2:
	return Rect2(_picture.position, _picture.size)


## The part of `of` that fills a picture `aspect` wide for its height, in its pixels: the full
## height, slid sideways to the animal as far as the picture goes. Never zoomed in.
static func crop_of(of: TrapPhotoData, aspect: float = 1.0) -> Rect2:
	var whole: Vector2 = of.texture.get_size()
	var part := Vector2(minf(whole.x, whole.y * aspect), whole.y)
	var x: float = clampf(of.subject.get_center().x * whole.x - part.x * 0.5, 0.0, whole.x - part.x)
	return Rect2(Vector2(x, 0.0), part)


func _lay_out() -> void:
	_edge.size = size + Vector2(2, 2)
	_frame.size = size
	_picture.size = size - Vector2(BORDER * 2.0, BORDER + STRIP)
	_milk.size = _picture.size
	for l: Label in [_date, _stamp]:
		var inset: float = 1.0 if l == _date else CAPTION_INSET
		l.position = Vector2(inset, size.y - STRIP)
		l.size = Vector2(size.x - inset * 2.0, STRIP)
	if photo != null:
		_cut.region = crop_of(photo, _picture.size.aspect())


func _text(align: HorizontalAlignment) -> Label:
	var l := Label.new()
	# Not as wide as its text while the paper is still small.
	l.clip_text = true
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_color_override(&"font_color", Palette.P07)
	add_child(l)
	return l
