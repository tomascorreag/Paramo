class_name PolaroidFan
extends Control

## Polaroids fanned out on the rim of a wheel whose hub is off screen: a camera trap's down
## the right side of the screen (SIDE), or like a hand of cards across the middle of it (HAND,
## JournalAlbum). The one pointed at comes out in front, upright, and the others slide along
## the rim to make room for it.
##
## The mouse's place ALONG the fan picks the polaroid (its height on the side), against the
## resting places, which never move. Asking which card is under the mouse would flicker: the
## cards move because of the answer. The card pointed at stays at its resting place along the
## fan, so it is always under the mouse.

signal pointed(i: int)
signal picked(i: int)
## A click beside the polaroids.
signal dismissed

enum Shape { SIDE, HAND }

const CARD := Polaroid.CARD
## The least screen a full card (CameraTrap.CARD_SIZE) needs down the side, and a hand of them.
const MIN_SIZE := Vector2(200, 200)
const HAND_MIN_SIZE := Vector2(300, 190)
## From the first of a new polaroid to its landing in the fan: out of the printer until
## _OUT_TIME, and from _GLIDE_FROM, before it has quite stopped, over to its place. The two
## overlap so that it never stands still and never jerks.
const PRINT_TIME: float = 2.1
const _OUT_TIME: float = 1.35
const _GLIDE_FROM: float = 1.2

## From the right edge to the middle of the outermost card.
const _INSET: float = 42.0
## What the fan at rest takes of the right side of the screen.
const WIDTH: float = _INSET + CARD.x * 0.5
## A hand is dealt from one pile and gathered back into it, card after card: the last one
## starts this share of the time after the first.
const DEAL_TIME: float = 0.5
const GATHER_TIME: float = 0.3
const _LATE: float = 0.35

## Least step between cards squeezed against an edge.
const _SQUEEZE: float = 5.0
## Share of the way left after a second is e^-this.
const _SPEED: float = 14.0
## The same while the others make room for a new card.
const _ROOM_SPEED: float = 6.0

var focus: int = -1
## Whether the fan is open around `focus`, or at rest.
var spread: bool = false
## From the card pointed at to the next.
var room: float = 48.0

var _shape: Shape
var _radius: float = 220.0
# How far the card pointed at comes out of the fan.
var _pull: float = 18.0
# Resting cards are this far apart at most, and their middles this far from the screen's
# edges at least.
var _step_most: float = 36.0
var _margin: float = 48.0
# How near the edge the last one may be pushed.
var _edge: float = 30.0

var _cards: Array[Polaroid] = []
# The card on its way from the printer to its place, and how long it has been.
var _printing: Polaroid
var _print_age: float = 0.0
var _print_tween: Tween

# 0 = all the cards lie in the pile, 1 = dealt. Between those they are on their way from the
# pile's pose to _ends, each a Transform2D of the card's middle.
var _dealt: float = 1.0
var _pile: Transform2D
var _ends: Array[Transform2D] = []
var _deal_tween: Tween
# Where the mouse went while the cards were on their way.
var _waiting_mouse: Vector2 = Vector2.INF


func _init(shape: Shape = Shape.SIDE) -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_shape = shape
	if shape == Shape.HAND:
		_radius = 420.0
		_step_most = 44.0
		_margin = 46.0
		room = 52.0
		_edge = 34.0


## The whole screen, for a window of `device` pixels at world scale `n`, in the fan's own
## texels.
func fit(device: Vector2, n: int) -> void:
	var m: int = CameraTrapViewer.fit_scale(device, n,
			MIN_SIZE if _shape == Shape.SIDE else HAND_MIN_SIZE)
	scale = Vector2.ONE * (float(m) / float(n))
	size = (device / float(m)).ceil()
	settle()


## Hold `captures`, their dates written by `date_for`. `deal` slides them in from off screen,
## the first one first; otherwise they are just there.
func fill(captures: Array[Dictionary], date_for: Callable, at: int, deal: bool) -> void:
	if _print_tween != null:
		_print_tween.kill()
	if _deal_tween != null:
		_deal_tween.kill()
	_dealt = 1.0
	_printing = null
	for c: Polaroid in _cards:
		remove_child(c)
		c.queue_free()
	_cards.clear()
	for capture: Dictionary in captures:
		var card := _new_card(capture, date_for.call(capture))
		_cards.append(card)
		add_child(card)
	focus = at
	if deal:
		spread = false
	_order()
	settle()
	if deal:
		for i in _cards.size():
			_cards[i].position.x += _INSET + CARD.x + 40.0 * i


func _new_card(capture: Dictionary, date_text: String) -> Polaroid:
	var c := Polaroid.new(capture["photo"], date_text)
	c.pivot_offset = CARD * 0.5
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## `capture` comes out of a printer as card `i`: from `from` to `out` (its top left corner),
## developing as it goes, then picked up and put down in its place, where the others make room.
func print_card(i: int, capture: Dictionary, date_text: String, from: Vector2, out: Vector2) -> void:
	if _printing != null:
		_land()
	var c := _new_card(capture, date_text)
	_cards.insert(i, c)
	add_child(c)
	focus = i
	spread = false
	_order()
	c.z_index = _cards.size()
	_printing = c
	_print_step(0.0, from, out)
	_print_tween = create_tween()
	_print_tween.tween_method(_print_step.bind(from, out), 0.0, PRINT_TIME, PRINT_TIME)
	_print_tween.tween_callback(_land)


# The new card `age` seconds after it began to come out.
func _print_step(age: float, from: Vector2, out: Vector2) -> void:
	_print_age = age
	var i: int = _cards.find(_printing)
	var glide: float = smoothstep(_GLIDE_FROM, PRINT_TIME, age)
	var at: Vector2 = from.lerp(out, smoothstep(0.0, _OUT_TIME, age)).lerp(place(i) - CARD * 0.5, glide)
	# Over the top of the others, not straight at them.
	at.y -= 8.0 * sin(glide * PI)
	_printing.position = at
	_printing.rotation = tilt_of(i) * glide
	_printing.lift(sin(glide * PI))
	_printing.develop(smoothstep(0.35, PRINT_TIME, age))


func _land() -> void:
	if _print_tween != null:
		_print_tween.kill()
	var i: int = _cards.find(_printing)
	var c := _printing
	_printing = null
	c.position = place(i) - CARD * 0.5
	c.rotation = tilt_of(i)
	c.lift(0.0)
	c.develop(1.0)
	_order()


# --- A hand of cards: dealt from a pile, and gathered -------------------------

## Put all the cards in one pile, posed as `pile`: the middle, turn and size of each.
func stack(pile: Transform2D) -> void:
	_pile = pile
	_dealt = 0.0
	_end_at_rest()
	_deal_step(0.0)


## From the pile to their places.
func deal_out() -> void:
	_waiting_mouse = Vector2.INF
	_end_at_rest()
	_deal_to(1.0, DEAL_TIME)
	_deal_tween.tween_callback(func() -> void:
		if _waiting_mouse.is_finite():
			_hover(_waiting_mouse))


## Back into the pile from wherever they are. The tween, for what has to wait for it.
func gather() -> Tween:
	if _dealt > 0.0:
		_ends.clear()
		for c: Polaroid in _cards:
			_ends.append(Transform2D(c.rotation, c.scale, 0.0, c.position + CARD * 0.5))
		_dealt = 1.0
	spread = false
	_order()
	_deal_to(0.0, GATHER_TIME)
	return _deal_tween


func is_dealt() -> bool:
	return _dealt >= 1.0


func _end_at_rest() -> void:
	_ends.clear()
	for i in _cards.size():
		_ends.append(Transform2D(tilt_of(i), place(i)))


func _deal_to(to: float, time: float) -> void:
	if _deal_tween != null:
		_deal_tween.kill()
	_deal_tween = create_tween()
	_deal_tween.tween_method(_deal_step, _dealt, to, time)


func _deal_step(share: float) -> void:
	_dealt = share
	for i in _cards.size():
		var late: float = _LATE * i / maxf(1.0, _cards.size() - 1.0)
		var way: float = smoothstep(late, late + 1.0 - _LATE, share)
		var c := _cards[i]
		c.position = _pile.origin.lerp(_ends[i].origin, way) - CARD * 0.5
		c.rotation = lerp_angle(_pile.get_rotation(), _ends[i].get_rotation(), way)
		c.scale = _pile.get_scale().lerp(_ends[i].get_scale(), way)


# ------------------------------------------------------------------------------

func is_printing() -> bool:
	return _printing != null


func card(i: int) -> Polaroid:
	return _cards[i]


func count() -> int:
	return _cards.size()


func point_at(i: int) -> void:
	if spread and i == focus:
		return
	focus = i
	spread = true
	_order()
	pointed.emit(i)


func rest() -> void:
	if spread:
		spread = false
		_order()


## Put every card where it is going.
func settle() -> void:
	if is_dealt():
		_move(1.0)


func _process(delta: float) -> void:
	if is_visible_in_tree() and is_dealt():
		# The others stay where they are until the new card is on its way to them.
		if _printing == null or _print_age > _GLIDE_FROM:
			_move(1.0 - exp(-(_SPEED if _printing == null else _ROOM_SPEED) * delta))


func _move(share: float) -> void:
	for i in _cards.size():
		var c := _cards[i]
		if c == _printing:
			continue
		var to: Vector2 = place(i) - CARD * 0.5
		var tilt: float = tilt_of(i)
		c.position = c.position.lerp(to, share)
		c.rotation = lerpf(c.rotation, tilt, share)
		# Landed, on whole pixels.
		if c.position.distance_squared_to(to) < 0.02 and absf(c.rotation - tilt) < 0.002:
			c.position = to
			c.rotation = tilt


# --- Where the cards go -------------------------------------------------------

# The screen's length along the fan, and half a card's.
func _length() -> float:
	return size.y if _shape == Shape.SIDE else size.x


func _half() -> float:
	return (CARD.y if _shape == Shape.SIDE else CARD.x) * 0.5


func _step() -> float:
	return minf(_step_most, (_length() - _margin * 2.0) / maxf(1.0, _cards.size() - 1.0))


## Where card `i`'s middle is along the fan, at rest.
func rest_at(i: int) -> float:
	return roundf(_length() * 0.5 + (i - (_cards.size() - 1) * 0.5) * _step())


func _along(i: int) -> float:
	if not spread or i == focus:
		return rest_at(i)
	var from: float = rest_at(focus)
	var way: float = signf(i - focus)
	# The cards on this side share what is left between the first one and the edge.
	var others: int = (_cards.size() - 1 - focus if way > 0.0 else focus) - 1
	var left: float = (_length() - _edge - from if way > 0.0 else from - _edge) - room
	var step: float = clampf(left / maxf(1.0, others), minf(_SQUEEZE, _step()), _step())
	return roundf(from + way * (room + (absi(i - focus) - 1) * step))


# The turn of a card that far along: its foot points at the hub.
func _angle(along: float) -> float:
	var out: float = asin(clampf((along - _length() * 0.5) / _radius, -1.0, 1.0))
	return -out if _shape == Shape.SIDE else out


# How much further from the middle of the screen the rim is there than at its nearest.
func _away(along: float) -> float:
	return _radius * (1.0 - cos(_angle(along)))


# The rim's nearest point: the side's inset, or as high as centres a hand on the screen.
func _rim() -> float:
	return size.x - _INSET if _shape == Shape.SIDE \
			else roundf((size.y - _away(rest_at(0))) * 0.5)


## Where the middle of card `i` is going.
func place(i: int) -> Vector2:
	var along: float = _along(i)
	var across: float = _rim() + _away(along)
	if spread and i == focus:
		across -= _pull
	return Vector2(roundf(across), along) if _shape == Shape.SIDE else Vector2(along, roundf(across))


func tilt_of(i: int) -> float:
	return 0.0 if spread and i == focus else _angle(_along(i))


# At rest each card lies on the one before, but in a hand under it: the first is the top of
# the pile. Open, the nearer to the focus the higher.
func _order() -> void:
	for i in _cards.size():
		var at_rest: int = i if _shape == Shape.SIDE else _cards.size() - 1 - i
		_cards[i].z_index = _cards.size() - absi(i - focus) if spread else at_rest


# --- The mouse ----------------------------------------------------------------

## The card the mouse picks at `at`, or -1 beside the fan.
func card_at(at: Vector2) -> int:
	if _cards.is_empty():
		return -1
	var last: int = _cards.size() - 1
	var out: float = _pull if spread else 0.0
	var along: float = at.y
	if _shape == Shape.SIDE:
		if at.x < size.x - _INSET - CARD.x * 0.5 - out:
			return -1
	else:
		along = at.x
		var rim: float = _rim() + _away(along)
		if at.y < rim - CARD.y * 0.5 - out or at.y > rim + CARD.y * 0.5:
			return -1
	if along < _along(0) - _half() or along > _along(last) + _half():
		return -1
	return clampi(roundi((along - rest_at(0)) / _step()), 0, last)


# The frontmost card drawn at `at`.
func _seen_at(at: Vector2) -> int:
	var top: int = -1
	for i in _cards.size():
		var c := _cards[i]
		var middle: Vector2 = c.position + CARD * 0.5
		if Rect2(CARD * -0.5, CARD).has_point((at - middle).rotated(-c.rotation)) \
				and (top < 0 or c.z_index > _cards[top].z_index):
			top = i
	return top


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		if is_dealt():
			_hover((event as InputEventMouseMotion).position)
		else:
			_waiting_mouse = (event as InputEventMouseMotion).position
		return
	var click := event as InputEventMouseButton
	if click == null or not click.pressed \
			or click.button_index not in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		return
	accept_event()
	if not is_dealt():
		return
	var on: int = card_at(click.position)
	if on >= 0 and click.button_index == MOUSE_BUTTON_LEFT:
		# The keys may have opened the fan elsewhere since the mouse last moved. Then it is
		# the card seen under the mouse that was clicked.
		if spread and on != focus:
			var seen: int = _seen_at(click.position)
			on = seen if seen >= 0 else on
		picked.emit(on)
	else:
		dismissed.emit()


func _hover(at: Vector2) -> void:
	var i: int = card_at(at)
	mouse_default_cursor_shape = CURSOR_ARROW if i < 0 else CURSOR_POINTING_HAND
	if i < 0:
		rest()
	else:
		point_at(i)
