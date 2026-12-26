class_name JournalPagePolaroid
extends Control

## The hand on a species page's own polaroid, when it is the player's camera-trap picture
## (JournalSpeciesPlate). Pointed at, the polaroid comes a little off the page and the next
## two of the same animal look out from behind it; clicked, JournalAlbum deals them all.
##
## This node is only the paper's rect, over the book: it does not move with the picture, so
## a corner turning out from under the mouse cannot make the hover flicker. What moves is
## JournalPhotoFloats, the plate's own pair and the ones made here to lie under it.

signal clicked

const _TIME: float = 0.16
## The polaroid's own turn, growth and rise when it is fully up.
const _TILT: float = deg_to_rad(-3.0)
const _GROWN: float = 1.05
const _RISE := Vector2(0, -2)
## The turns of the ones behind it and how far they look out, the nearest first.
const _BEHIND: Array[float] = [deg_to_rad(5.0), deg_to_rad(12.0)]
const _OUT: Array[Vector2] = [Vector2(4, 0), Vector2(8, 2)]
## A card's paper round the window of the page's frame: a Polaroid at the page's size. They
## are not taped to anything.
const _CARD_AT := Vector2i(-3, -3)
const _CARD_SIZE := Vector2i(50, 60)
const _SHADOW := Vector2(2, 3)
const _SHADOW_ALPHA: float = 0.35

# The plate's photograph and its frame.
var _own: Array[JournalPhotoFloat] = []
# A pair for each of _BEHIND, and the shadow of the one on top.
var _pairs: Array[Array] = []
var _shadow: JournalPhotoFloat
var _behind: int = 0
# The picture's middle on the screen's side of the page's bend, in the parent's space.
var _pivot: Vector2
var _window: Rect2
var _up: float = 0.0
var _tween: Tween


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = CURSOR_POINTING_HAND
	visible = false
	mouse_entered.connect(_lift.bind(1.0))
	mouse_exited.connect(_lift.bind(0.0))
	visibility_changed.connect(func() -> void:
		if not is_visible_in_tree():
			_set_up(0.0))


## Take hold of the polaroid whose photograph and frame are `photo` and `frame`, laid on
## `page` at `window` and `frame_rect` with its paper at `paper` (all in `content`'s space).
## `pictures` are all there are of the animal, the one shown first.
func hold(photo: JournalPhotoFloat, frame: JournalPhotoFloat, pictures: Array[Dictionary],
		page: PageWarp, content: Control, window: Rect2i, frame_rect: Rect2i, paper: Rect2i) -> void:
	_own = [photo, frame]
	if _shadow == null:
		_make_the_rest(photo)
	var origin: Vector2 = page.position + content.position
	var bend := Vector2(0.0, page.offset_at(content.position + Vector2(window.get_center())))
	_window = Rect2(origin + Vector2(window.position) + bend, window.size)
	_pivot = _window.get_center()
	position = origin + Vector2(paper.position) + bend
	size = paper.size
	_behind = mini(_BEHIND.size(), pictures.size() - 1)
	for k in _behind:
		var pair: Array = _pairs[k]
		var picture := pictures[k + 1]["photo"] as TrapPhotoData
		(pair[0] as JournalPhotoFloat).texture = picture.texture
		(pair[0] as JournalPhotoFloat).print_part(JournalSpeciesPlate.printed_part(picture))
		# Its edge is under the paper's.
		(pair[0] as JournalPhotoFloat).place(page, content, window.grow(1))
		(pair[1] as JournalPhotoFloat).texture = Polaroid.FRAME
		(pair[1] as JournalPhotoFloat).place(page, content, Rect2i(window.position + _CARD_AT, _CARD_SIZE))
	_shadow.texture = frame.texture
	_shadow.place(page, content, frame_rect)
	_set_up(_up)


## Where the photograph is on the screen as it is drawn now, as the pose of a Polaroid card
## showing the same crop at the same size: that card's middle, turn and scale.
func card_pose() -> Transform2D:
	var to_screen: Transform2D = (get_parent() as Control).get_global_transform_with_canvas()
	var grown: float = lerpf(1.0, _GROWN, _up)
	var card_window: Vector2 = Polaroid.CARD - Vector2(Polaroid.BORDER * 2.0, Polaroid.BORDER + Polaroid.STRIP)
	var share: float = _window.size.x * grown / card_window.x
	# A card's picture sits above the card's middle.
	var up: float = (Polaroid.STRIP - Polaroid.BORDER) * 0.5 * share
	var turn: float = _TILT * _up
	var middle: Vector2 = _pivot + _RISE * _up + Vector2(0.0, up).rotated(turn)
	return Transform2D(turn, to_screen.get_scale() * share, 0.0, to_screen * middle)


func _gui_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		clicked.emit()


func _lift(to: float) -> void:
	if _tween != null:
		_tween.kill()
	if not is_visible_in_tree():
		return
	_tween = create_tween()
	_tween.tween_method(_set_up, _up, to, _TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _set_up(to: float) -> void:
	_up = to
	if _shadow == null:
		return
	var grown: float = lerpf(1.0, _GROWN, to)
	for f: JournalPhotoFloat in _own:
		if is_instance_valid(f):
			f.pose(_pivot, _TILT * to, grown, _RISE * to)
	var shown: bool = to > 0.0 and is_visible_in_tree()
	_shadow.visible = shown
	_shadow.print_flat(Palette.with_alpha(Palette.SHADOW, _SHADOW_ALPHA * to))
	_shadow.pose(_pivot, _TILT * to, grown, _SHADOW * to)
	for k in _pairs.size():
		for f: JournalPhotoFloat in _pairs[k]:
			f.visible = shown and k < _behind
			f.pose(_pivot, _BEHIND[k] * to, 1.0, _OUT[k] * to)


# Under the plate's own pair, the furthest first.
func _make_the_rest(photo: JournalPhotoFloat) -> void:
	var host := get_parent()
	var under: Array[JournalPhotoFloat] = []
	for k in _BEHIND.size():
		var pair: Array[JournalPhotoFloat] = [
			JournalPhotoFloat.new(CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS),
			JournalPhotoFloat.new(CanvasItem.TEXTURE_FILTER_NEAREST),
		]
		_pairs.append(pair)
		under = pair + under
	_shadow = JournalPhotoFloat.new(CanvasItem.TEXTURE_FILTER_NEAREST)
	under.append(_shadow)
	for f: JournalPhotoFloat in under:
		f.name = "UnderFloat"
		host.add_child(f)
		host.move_child(f, photo.get_index())
		tree_exiting.connect(f.queue_free)
