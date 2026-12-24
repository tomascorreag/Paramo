class_name JournalAlbum
extends Control

## Every polaroid the player has of one animal, over the dimmed book: dealt out of the one on
## the animal's page (JournalPagePolaroid) into a hand of cards, and gathered back into it.
## One card can be picked to see its whole picture; with only one there is no hand to deal,
## and it goes straight to that.
##
## Esc, or a click beside the cards, goes one step back. Space closes the book, and this
## with it.

## The last card is back on the page, or the book closed.
signal closed

const _DIM_ALPHA: float = 0.6
## Over a hand of any size: its cards take one z each.
const _Z_LARGE: int = 1000

var _pictures: Array[Dictionary] = []
var _index: int = 0
# On its way back to the page.
var _leaving: bool = false
var _dim_tween: Tween
var _fade_tween: Tween

var _dim: ColorRect
var _hand: PolaroidFan
var _big: PolaroidLarge


func _init() -> void:
	name = "Album"
	visible = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim = ColorRect.new()
	_dim.color = Palette.with_alpha(Palette.PANEL_BG, 0.0)
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.gui_input.connect(_on_dim_input)
	add_child(_dim)
	_hand = PolaroidFan.new(PolaroidFan.Shape.HAND)
	_hand.pointed.connect(func(i: int) -> void: _index = i)
	_hand.picked.connect(enlarge)
	_hand.dismissed.connect(back)
	add_child(_hand)
	_big = PolaroidLarge.new()
	_big.z_index = _Z_LARGE
	# The hand is behind it in the middle of the screen, so it makes way.
	_big.grown.connect(func(share: float) -> void: _hand.modulate.a = 1.0 - share)
	_big.clicked.connect(func(_on_animal: bool) -> void: back())
	add_child(_big)


func _ready() -> void:
	resized.connect(_fit)


func is_open() -> bool:
	return visible


func is_enlarged() -> bool:
	return _big.is_out()


## Deal `pictures` (SpeciesCodex.pictures_of) from the card lying at `from` on the screen.
func open(pictures: Array[Dictionary], from: Transform2D) -> void:
	if pictures.is_empty():
		return
	end()
	_pictures = pictures.duplicate()
	_index = 0
	visible = true
	_fit()
	_hand.fill(_pictures, Polaroid.date_of, 0, false)
	_hand.stack(Transform2D(from.get_rotation(), from.get_scale() / _hand.scale, 0.0,
			from.origin / _hand.scale))
	_dim_to(_DIM_ALPHA, PolaroidFan.DEAL_TIME * 0.6)
	if _pictures.size() == 1:
		enlarge(0)
	else:
		_hand.deal_out()


## Picture `i` comes out of the hand and grows until all of it shows.
func enlarge(i: int) -> void:
	if not visible or _leaving or i < 0 or i >= _hand.count():
		return
	_index = i
	if _hand.is_dealt():
		_hand.point_at(i)
	_big.enlarge(_hand, i, _pictures[i])


## One step back: to the hand, from that to the page.
func back() -> void:
	if not visible or _leaving:
		return
	if not is_enlarged():
		_leave(_hand.gather(), PolaroidFan.GATHER_TIME)
	elif _hand.count() > 1:
		_big.shrink()
	else:
		_leave(_big.shrink(), PolaroidFan.GATHER_TIME)


# A click beside the enlarged picture. The hand takes its own, but lets the mouse
# through while one of its cards is out.
func _on_dim_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click != null and click.pressed \
			and click.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		_dim.accept_event()
		back()


func _leave(way: Tween, time: float) -> void:
	_leaving = true
	_dim_to(0.0, time)
	way.tween_callback(end)


## The book is going down: fade with it.
func fade(time: float) -> void:
	if not visible:
		return
	_leaving = true
	_fade_tween = create_tween()
	_fade_tween.tween_property(self, ^"modulate:a", 0.0, time)
	_fade_tween.tween_callback(end)


## Gone, at once.
func end() -> void:
	if not visible:
		return
	for tween: Tween in [_dim_tween, _fade_tween]:
		if tween != null:
			tween.kill()
	_big.put_back()
	_hand.fill([] as Array[Dictionary], Polaroid.date_of, -1, false)
	_pictures = []
	_leaving = false
	_dim.color.a = 0.0
	modulate.a = 1.0
	visible = false
	closed.emit()


func _fit() -> void:
	if not visible:
		return
	var n: int = maxi(1, roundi(get_viewport().get_final_transform().get_scale().x))
	var device: Vector2 = get_viewport_rect().size * float(n)
	_hand.fit(device, n)
	_big.fit(device, n)


func _dim_to(alpha: float, time: float) -> void:
	if _dim_tween != null:
		_dim_tween.kill()
	_dim_tween = create_tween()
	_dim_tween.tween_property(_dim, ^"color:a", alpha, time)


# Before the journal's own: a child hears _input first.
func _input(event: InputEvent) -> void:
	# Space is also ui_accept, and is the journal's.
	if not visible or PauseMenu.is_blocking() or event.is_action_pressed(&"toggle_journal"):
		return
	if event.is_action_pressed(&"pause"):
		get_viewport().set_input_as_handled()
		back()
	elif event.is_action_pressed(&"ui_accept"):
		get_viewport().set_input_as_handled()
		if not is_enlarged():
			enlarge(_index)
	else:
		for step: Array in [[&"ui_left", -1], [&"ui_right", 1], [&"ui_up", -1], [&"ui_down", 1]]:
			if event.is_action_pressed(step[0]):
				get_viewport().set_input_as_handled()
				_step(step[1])
				return


func _step(by: int) -> void:
	var to: int = _index + by
	if _leaving or not _hand.is_dealt() or to < 0 or to >= _hand.count():
		return
	if is_enlarged():
		enlarge(to)
	else:
		_hand.point_at(to)
