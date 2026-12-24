class_name PolaroidLarge
extends Polaroid

## The polaroid picked out of a PolaroidFan: that same card, grown to the middle of the
## screen until it shows the whole picture, and put back again. Shared by a
## camera trap's card (CameraTrapViewer) and the journal's album (JournalAlbum).

## How far it is out of its card, 0 to 1, whenever that changes.
signal grown(share: float)
signal clicked(on_animal: bool)

const _GROW_TIME: float = 0.22

## Show that the animal can be clicked.
var links_animal: bool = false

# The card it grew out of, hidden meanwhile. It keeps its place in the fan.
var _card: Polaroid
var _fan: PolaroidFan
var _out: bool = false
var _share: float = 0.0
var _tween: Tween


func _init() -> void:
	super()
	visible = false
	gui_input.connect(_on_input)


func is_out() -> bool:
	return _out


func share() -> float:
	return _share


## For a window of `device` pixels at world scale `n`.
func fit(device: Vector2, n: int) -> void:
	scale = Vector2.ONE * (float(CameraTrapViewer.fit_scale(device, n, LARGE)) / float(n))
	_grow(_share)


## Card `i` of `fan`, which shows `capture`, comes out. With another one already out they
## change places at full size.
func enlarge(fan: PolaroidFan, i: int, capture: Dictionary) -> void:
	var from: float = 1.0 if _out else 0.0
	put_back()
	_fan = fan
	_fan.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card = fan.card(i)
	_card.visible = false
	_out = true
	put_in(capture["photo"])
	write(date_of(capture), stamp_of(capture))
	visible = true
	_grow_to(1.0, from)


## Back to its card. The tween, for what has to wait for it.
func shrink() -> Tween:
	_out = false
	_fan.mouse_filter = Control.MOUSE_FILTER_STOP
	_grow_to(0.0, _share)
	_tween.tween_callback(func() -> void:
		# Over, so not killed: something may follow in it.
		_tween = null
		put_back())
	return _tween


## The same, at once.
func put_back() -> void:
	if _tween != null:
		_tween.kill()
	if _card != null:
		_card.visible = true
		_fan.mouse_filter = Control.MOUSE_FILTER_STOP
	_card = null
	_out = false
	visible = false
	_grow(0.0)


func _grow_to(to: float, from: float) -> void:
	if _tween != null:
		_tween.kill()
	_grow(from)
	_tween = create_tween()
	_tween.tween_method(_grow, from, to, _GROW_TIME) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


# From the card's place, shape and tilt to the middle of the screen.
func _grow(to: float) -> void:
	_share = to
	grown.emit(to)
	if _card == null:
		return
	var n: float = maxf(1.0, roundf(get_viewport().get_final_transform().get_scale().x))
	var middle: Vector2 = (get_viewport_rect().size * n * 0.5).round() / n
	size = (CARD * _card.scale * _fan.scale / scale).lerp(LARGE, to)
	pivot_offset = size * 0.5
	rotation = _card.rotation * (1.0 - to)
	position = ((_card.position + CARD * 0.5) * _fan.scale).lerp(middle, to) - size * 0.5
	caption_share(to)


func _on_input(event: InputEvent) -> void:
	var mouse := event as InputEventMouse
	if mouse == null or not _out:
		return
	var picture := picture_rect()
	var on_it: bool = photo.hits((mouse.position - picture.position) / picture.size)
	mouse_default_cursor_shape = CURSOR_POINTING_HAND if on_it and links_animal else CURSOR_ARROW
	var click := event as InputEventMouseButton
	if click == null or not click.pressed \
			or click.button_index not in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		return
	accept_event()
	clicked.emit(on_it and click.button_index == MOUSE_BUTTON_LEFT)
