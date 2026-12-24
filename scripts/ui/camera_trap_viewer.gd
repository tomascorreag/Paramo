class_name CameraTrapViewer
extends CanvasLayer

## The pictures on one camera trap's card, over a paused world:
##
##     a drag a box ... x                          [ ]
##    [                  ]  -- the polaroid       [ ]   -- pick one ->  [ the whole ]
##    [  the photograph  ]     prints out of  -> [ ]                    [  picture  ]
##    [                  ]     the side           [ ]                      day 3
##         [ stand ]
##     a monitor (Screen.png)                 PolaroidFan             a large Polaroid
##
## The monitor is only for NEW pictures, one after another, the oldest first: the player
## drags a box around the animal (TrapPhotoData.match_of), the picture is annotated and its
## polaroid prints into the fan. With nothing new the monitor never comes up. A picture left
## unannotated has no polaroid yet: it keeps the trap's gold mark up and is there the next
## time. The first animal of a species also opens its page in the journal.
##
## Esc, or a click outside, goes one step back (monitor or large polaroid, fan, game); Space
## and the x close everything.
##
## The photograph is the one thing here drawn with LINEAR filtering. It is a
## photograph at window resolution, not art on the pixel grid.
##
## Sits AFTER FieldJournal in gameplay_base: _input runs last-node-first, so
## Space and Esc close this before the journal or the pause menu see them.

const GROUP: StringName = &"camera_trap_viewer"

const _ART: Texture2D = preload("res://assets/sprites/UX/Panels/Screen.png")
const _GLASS_SHADER: Shader = preload("res://assets/shaders/trap_screen.gdshader")
## The colour the screen glows in; the player's box is lit in it too (BoxGlow).
const _GREEN: Color = Palette.P17
const _BOX: StyleBox = preload("res://resources/ui/styleboxes/frame_green.tres")
## Measured on _ART: all that is drawn, down to the foot of the stand; and the glass.
const MONITOR := Rect2(64, 16, 352, 254)
const GLASS := Rect2(83, 38, 314, 194)
## Rows for text, on the casing over and under the glass.
const _TOP_ROW: float = 20.0
const _BOTTOM_ROW: float = 240.0
## The 16:9 photograph at the height of the glass, which it fills. The glass is narrower, so a
## strip on either side is behind the casing: VISIBLE is what is left, in texels of the
## photograph. The large polaroid is where the whole picture is seen.
const PHOTO_SIZE := Vector2(345, 194)
const PHOTO_AT := Vector2(-15, 0)
const VISIBLE := Rect2(15, 0, 314, 194)

const _DIM_ALPHA: float = 0.6
## How well the player's box has to fit (TrapPhotoData.match_of). Forgiving: twice the
## animal's width and height, or half of them, is still right.
const ENOUGH: float = 0.25
## A shorter drag than this, in texels, was a click.
const _MIN_DRAG: float = 4.0
## How long the name stays up before the polaroid prints, and how long the polaroid has to
## settle before the journal covers it.
const REVEAL_TIME: float = 0.9
const LAND_TIME: float = 0.5
## A box in the right place lights up as it snaps to the animal: how much, and how long it
## takes to fade.
const _FLASH: float = 0.4
const _FLASH_TIME: float = 0.45
const _SLIDE_TIME: float = 0.25

# Draw order: the polaroids use z 0 to CameraTrap.CARD_SIZE, and print from BEHIND the monitor.
const _Z_MONITOR: int = 20
const _Z_LARGE: int = 30

var _trap: CameraTrap
# The new picture on the monitor, an index into the trap's captures. -1 = the monitor is away.
var _new: int = -1
# The polaroid pointed at, in the fan.
var _index: int = -1
# What the monitor says over an animal still to find.
var _hint: String = "UI_TRAP_FIND"
# An animal was found: its name, the print and what follows are playing.
var _sequence: Tween
# It is the first of its species, so the journal opens at the end of that.
var _is_first: bool = false
var _codex: SpeciesCodex

# Where the drag began, in texels of the photograph. INF = none.
var _drag_from: Vector2 = Vector2.INF
# The monitor's resting place, and how far under the screen's edge it is (0 to 1).
var _panel_at: Vector2
var _sunk: float = 1.0
var _slide_tween: Tween

var _dim: ColorRect
var _fan: PolaroidFan
var _panel: Control
var _title: Label
var _ring: Panel
var _glow: BoxGlow
var _photo: TextureRect
var _reticle: Reticle
var _big: PolaroidLarge
var _empty: Label
var _stamp: Label


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = UILayers.CAMERA_TRAP
	add_to_group(GROUP)
	visible = false
	_build()
	get_viewport().size_changed.connect(_fit)


# --- Fitting the window -------------------------------------------------------

# The view is only 480x270 when the window fills the monitor: the scale N comes
# from the SCREEN, so a smaller window sees fewer texels (a 1080p window on a 1440p
# monitor 384x216, which the fan fits and the monitor does not). Same answer as FieldJournal.fit_to:
# draw at M/N, M the largest whole scale that fits, so texels stay whole.
func _fit() -> void:
	var n: int = _world_scale()
	var device: Vector2 = _panel.get_viewport_rect().size * float(n)
	_fan.fit(device, n)
	var fan_m: float = _fan.scale.x * float(n)
	# The monitor stands on the bottom edge, in the middle of what the fan leaves.
	var m: int = fit_scale(device, n, MONITOR.size + Vector2(PolaroidFan.WIDTH, 0.0))
	_panel.scale = Vector2.ONE * (float(m) / float(n))
	var left: float = maxf(0.0, (device.x - PolaroidFan.WIDTH * fan_m - MONITOR.size.x * m) * 0.5)
	_panel_at = Vector2(floorf(left) - MONITOR.position.x * m, ceilf(device.y - _panel.size.y * m)) / float(n)
	_sink(_sunk)
	_big.fit(device, n)


func _world_scale() -> int:
	return maxi(1, roundi(get_viewport().get_final_transform().get_scale().x))


## Device pixels per texel for a panel of `size` in a window of `device` pixels at world
## scale `n`.
static func fit_scale(device: Vector2, n: int, size: Vector2) -> int:
	return clampi(mini(floori(device.x / size.x), floori(device.y / size.y)), 1, n)


# --- Opening and closing ------------------------------------------------------

func is_open() -> bool:
	return _trap != null


func open(trap: CameraTrap) -> void:
	if trap == null or is_open() or PauseMenu.is_blocking():
		return
	_trap = trap
	_codex = get_tree().get_first_node_in_group(SpeciesCodex.GROUP) as SpeciesCodex
	visible = true
	_fit()
	get_tree().paused = true
	_index = _prints().size() - 1
	_fan.mouse_filter = Control.MOUSE_FILTER_STOP
	_fill_fan(true)
	var next: int = _next_new(-1, 1)
	if next >= 0:
		_show_new(next)
		_slide(0.0)
	_refresh()


func close() -> void:
	if not is_open():
		return
	_stop_sequence()
	_aim(false)
	if _slide_tween != null:
		_slide_tween.kill()
	_sink(1.0)
	_big.put_back()
	_trap = null
	_new = -1
	_index = -1
	visible = false
	get_tree().paused = false


# Leaving the tree open (quit to title reloads the scene) must not leave the
# next scene paused.
func _exit_tree() -> void:
	close()


## Whether a new picture is up for its animal to be found.
func is_annotating() -> bool:
	return _new >= 0


## Whether a polaroid is out of the fan, showing its whole picture.
func is_enlarged() -> bool:
	return _big.is_out()


# The captures that have a polaroid, oldest first.
func _prints() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for capture: Dictionary in _trap.captures:
		if bool(capture["found"]):
			out.append(capture)
	return out


# The nearest capture after (or before) `from` whose animal is still to find, or -1.
func _next_new(from: int, way: int) -> int:
	var i: int = from + way
	while i >= 0 and i < _trap.captures.size():
		if not bool(_trap.captures[i]["found"]):
			return i
		i += way
	return -1


# --- Keys ---------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if not is_open() or PauseMenu.is_blocking():
		return
	# Space is also ui_accept, so it is asked about first.
	if event.is_action_pressed(&"toggle_journal"):
		get_viewport().set_input_as_handled()
		close()
	elif event.is_action_pressed(&"pause"):
		get_viewport().set_input_as_handled()
		back()
	elif event.is_action_pressed(&"ui_accept"):
		get_viewport().set_input_as_handled()
		if not is_annotating() and not is_enlarged():
			enlarge(_index)
	else:
		for step: Array in [[&"ui_left", -1], [&"ui_right", 1], [&"ui_up", -1], [&"ui_down", 1]]:
			if event.is_action_pressed(step[0]):
				get_viewport().set_input_as_handled()
				_step(step[1])
				return


func _step(by: int) -> void:
	if is_annotating():
		var to: int = _next_new(_new, by)
		if to >= 0 and _sequence == null:
			_show_new(to)
	elif _index + by >= 0 and _index + by < _fan.count():
		if is_enlarged():
			enlarge(_index + by)
		else:
			_fan.point_at(_index + by)


## One step back: to the polaroids, from those to the game.
func back() -> void:
	if is_enlarged():
		_big.shrink()
	elif is_annotating() and not _prints().is_empty():
		var printed: bool = _fan.count() == _prints().size()
		_stop_sequence()
		if not printed:
			_index = clampi(_index, 0, _prints().size() - 1)
			_fill_fan(false)
		_put_monitor_away()
	else:
		close()


# --- The monitor: a new picture -----------------------------------------------

func _show_new(i: int) -> void:
	_new = i
	_hint = "UI_TRAP_FIND"
	_drop_box()
	var photo := _trap.captures[i]["photo"] as TrapPhotoData
	_photo.texture = photo.texture
	if _codex != null:
		_codex.photo_shown(photo)
	_fan.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_refresh()


func _put_monitor_away() -> void:
	_new = -1
	_drop_box()
	_aim(false)
	_fan.mouse_filter = Control.MOUSE_FILTER_STOP
	_slide(1.0)


func _slide(to: float) -> void:
	if _slide_tween != null:
		_slide_tween.kill()
	_slide_tween = create_tween()
	_slide_tween.tween_method(_sink, _sunk, to, _SLIDE_TIME) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN if to > 0.0 else Tween.EASE_OUT)


func _sink(share: float) -> void:
	_sunk = share
	_panel.visible = share < 1.0
	var n: float = float(_world_scale())
	var drop: float = roundf(share * MONITOR.size.y * _panel.scale.y * n) / n
	_panel.position = _panel_at + Vector2(0.0, drop)
	_shade()


func _on_photo_input(event: InputEvent) -> void:
	if not is_annotating():
		return
	var mouse := event as InputEventMouse
	if mouse == null:
		return
	# A drag goes on outside the glass, and stops at its edge.
	var at: Vector2 = mouse.position.clamp(VISIBLE.position, VISIBLE.end)
	var click := event as InputEventMouseButton
	if click == null:
		_aim(true, at)
		if _drag_from.is_finite():
			_draw_box(_between(_drag_from, at))
	elif click.button_index == MOUSE_BUTTON_LEFT:
		_photo.accept_event()
		if click.pressed:
			if _sequence == null:
				_drop_box()
				_drag_from = at
			elif _fan.is_printing() and not _is_first and _next_new(-1, 1) >= 0:
				# In a hurry: the next picture, while the polaroid finds its own way.
				_after_print()
		elif _drag_from.is_finite():
			var box := _between(_drag_from, at)
			_drag_from = Vector2.INF
			_aim(VISIBLE.has_point(mouse.position), at)
			if maxf(box.size.x, box.size.y) < _MIN_DRAG:
				_drop_box()
			else:
				guess(Rect2(box.position / PHOTO_SIZE, box.size / PHOTO_SIZE))


static func _between(a: Vector2, b: Vector2) -> Rect2:
	return Rect2(a, b - a).abs()


func _draw_box(box: Rect2) -> void:
	_ring.position = box.position.round()
	_ring.size = box.size.round()
	_ring.visible = true


func _drop_box() -> void:
	_drag_from = Vector2.INF
	_ring.visible = false
	_glow.flash = 0.0


# The reticle stands in for the mouse pointer over the glass, and only there.
func _aim(on: bool, at: Vector2 = Vector2.ZERO) -> void:
	if _reticle.visible != on:
		_reticle.visible = on
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if on else Input.MOUSE_MODE_VISIBLE
	_reticle.position = (PHOTO_AT + at).floor()


func _on_photo_left() -> void:
	if not _drag_from.is_finite():
		_aim(false)


## The player says the animal fills `box`, in fractions of the picture.
func guess(box: Rect2) -> void:
	if not is_annotating() or _sequence != null:
		return
	var capture: Dictionary = _trap.captures[_new]
	var photo := capture["photo"] as TrapPhotoData
	if photo.match_of(box) < ENOUGH:
		_drop_box()
		# The right place and a poor fit is another mistake than the wrong place.
		var on_it: bool = box.has_point(photo.subject.get_center()) or photo.hits(box.get_center())
		_hint = "UI_TRAP_LOOSE" if on_it else "UI_TRAP_MISS"
		_refresh()
		return
	_trap.mark_found(capture)
	# The player's box snaps to the animal.
	_draw_box(Rect2(box.position * PHOTO_SIZE, box.size * PHOTO_SIZE))
	var id: StringName = (capture["species"] as AnimalData).id
	_is_first = _codex != null and not _codex.is_known(id)
	if _codex != null:
		_codex.keep_picture(id, capture)
	if _is_first:
		_codex.discover(id)
	_sequence = create_tween()
	_sequence.tween_property(_ring, ^"position", (photo.subject.position * PHOTO_SIZE).round(), 0.12)
	_sequence.parallel().tween_property(_ring, ^"size", (photo.subject.size * PHOTO_SIZE).round(), 0.12)
	_sequence.tween_property(_glow, ^"flash", 0.0, _FLASH_TIME).from(_FLASH)
	_sequence.parallel().tween_interval(REVEAL_TIME)
	_sequence.tween_callback(_print)
	_sequence.tween_interval(PolaroidFan.PRINT_TIME)
	if _is_first:
		_sequence.tween_interval(LAND_TIME)
		_sequence.tween_callback(_open_page.bind(id))
	else:
		_sequence.tween_callback(_after_print)
	_refresh()


# The polaroid of the picture on the monitor comes out from behind its casing.
func _print() -> void:
	var capture: Dictionary = _trap.captures[_new]
	_index = _prints().find(capture)
	var side := Vector2(MONITOR.end.x, GLASS.get_center().y)
	var slot: Vector2 = (_panel.position + side * _panel.scale) / _fan.scale
	slot.y -= PolaroidFan.CARD.y * 0.5
	_fan.print_card(_index, capture, Polaroid.date_of(capture),
			slot - Vector2(PolaroidFan.CARD.x + 2.0, 0.0), slot + Vector2(4.0, 0.0))


func _after_print() -> void:
	_stop_sequence()
	var next: int = _next_new(-1, 1)
	if next >= 0:
		_show_new(next)
	else:
		_put_monitor_away()


func _stop_sequence() -> void:
	if _sequence != null:
		_sequence.kill()
		_sequence = null
	_drop_box()


func _open_page(id: StringName) -> void:
	close()
	var journal := get_tree().get_first_node_in_group(&"journal") as FieldJournal
	if journal != null:
		journal.present(id)


# --- The polaroids ------------------------------------------------------------

func _fill_fan(deal: bool) -> void:
	_big.put_back()
	_fan.fill(_prints(), Polaroid.date_of, _index, deal)


## Polaroid `i` comes out of the fan and grows until it shows the whole picture.
func enlarge(i: int) -> void:
	if not is_open() or is_annotating() or i < 0 or i >= _fan.count():
		return
	_index = i
	_fan.point_at(i)
	_big.enlarge(_fan, i, _prints()[i])


# A click on the animal opens its page; anywhere else on the polaroid puts it back.
func _on_large_clicked(on_animal: bool) -> void:
	if on_animal:
		_open_page((_prints()[_index]["species"] as AnimalData).id)
	else:
		_big.shrink()


# --- What it says -------------------------------------------------------------

# The polaroids lie over the world itself; everything else needs it out of the way.
func _shade() -> void:
	_dim.color.a = _DIM_ALPHA * (1.0 if _empty.visible else maxf(1.0 - _sunk, _big.share()))


func _refresh() -> void:
	if not is_open():
		return
	_empty.visible = _trap.captures.is_empty()
	_shade()
	if not is_annotating():
		return
	var capture: Dictionary = _trap.captures[_new]
	var hidden: bool = not bool(capture["found"])
	_title.text = _hint if hidden else "UI_TRAP_TITLE"
	_title.add_theme_color_override(&"font_color", Palette.ACCENT if hidden else Palette.TEXT)
	_stamp.text = Polaroid.stamp_of(capture)


# These lines are finished sentences, so a Label cannot re-translate them.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_refresh()
		if is_open() and _sequence == null:
			var large: bool = is_enlarged()
			_fill_fan(false)
			if large:
				enlarge(_index)


# --- Building ---------------------------------------------------------------

func _build() -> void:
	_dim = ColorRect.new()
	_dim.color = Palette.PANEL_BG
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	# Full-rect and STOP: it also keeps clicks off the HUD underneath.
	_dim.gui_input.connect(func(e: InputEvent) -> void:
		var click := e as InputEventMouseButton
		if click != null and click.pressed \
				and click.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			back())
	add_child(_dim)
	_empty = Label.new()
	_empty.text = "UI_TRAP_EMPTY"
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty.set_anchors_preset(Control.PRESET_FULL_RECT)
	_empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_empty)
	_fan = PolaroidFan.new()
	_fan.pointed.connect(func(i: int) -> void: _index = i)
	_fan.picked.connect(enlarge)
	_fan.dismissed.connect(back)
	add_child(_fan)
	_build_monitor()
	_big = PolaroidLarge.new()
	_big.links_animal = true
	_big.z_index = _Z_LARGE
	_big.grown.connect(func(_share: float) -> void: _shade())
	_big.clicked.connect(_on_large_clicked)
	add_child(_big)


func _casing_button(text: String, x: float, pressed: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.position = Vector2(x, _TOP_ROW - 2.0)
	b.size = Vector2(14, 14)
	b.pressed.connect(pressed)
	_panel.add_child(b)


func _build_monitor() -> void:
	_panel = Control.new()
	_panel.size = _ART.get_size()
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.z_index = _Z_MONITOR
	add_child(_panel)
	# A click on the casing is not a click beside the monitor.
	var casing := Control.new()
	casing.position = MONITOR.position
	casing.size = MONITOR.size
	_panel.add_child(casing)
	var glass := Control.new()
	glass.position = GLASS.position
	glass.size = GLASS.size
	glass.clip_contents = true
	_panel.add_child(glass)
	_photo = TextureRect.new()
	_photo.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_photo.position = PHOTO_AT
	_photo.size = PHOTO_SIZE
	_photo.mouse_filter = Control.MOUSE_FILTER_STOP
	_photo.gui_input.connect(_on_photo_input)
	_photo.mouse_exited.connect(_on_photo_left)
	glass.add_child(_photo)
	_ring = Panel.new()
	_ring.add_theme_stylebox_override(&"panel", _BOX)
	_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ring.visible = false
	# Not the photograph's filter, which it would inherit.
	_ring.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_photo.add_child(_ring)
	_glow = BoxGlow.new()
	_glow.set_anchors_preset(Control.PRESET_FULL_RECT)
	_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ring.add_child(_glow)
	_reticle = Reticle.new()
	_reticle.visible = false
	glass.add_child(_reticle)
	# Over all of that, with a hole where the art is black: it rounds the corners.
	var art := TextureRect.new()
	art.texture = _ART
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = _GLASS_SHADER
	mat.set_shader_parameter(&"glass", Vector4(GLASS.position.x, GLASS.position.y, GLASS.size.x, GLASS.size.y))
	mat.set_shader_parameter(&"tint", Vector3(_GREEN.r, _GREEN.g, _GREEN.b))
	art.material = mat
	_panel.add_child(art)
	_casing_button("<", GLASS.position.x, back)
	_casing_button("x", GLASS.end.x - 14.0, close)
	_title = _label(_TOP_ROW, 16.0, HORIZONTAL_ALIGNMENT_CENTER)
	_stamp = _label(_BOTTOM_ROW, 0.0, HORIZONTAL_ALIGNMENT_CENTER)


# A line on the casing, as wide as the glass less `inset` at both ends.
func _label(y: float, inset: float, align: HorizontalAlignment) -> Label:
	var l := Label.new()
	l.position = Vector2(GLASS.position.x + inset, y)
	l.size = Vector2(GLASS.size.x - inset * 2.0, 10)
	l.horizontal_alignment = align
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_color_override(&"font_color", Palette.TEXT)
	_panel.add_child(l)
	return l


# ----------------------------------------------------------------------------

## What makes the player's box look lit, like the phosphor of an old screen: the screen's
## green ADDED to the line under it, which doubles it into a bright one, and to the picture on
## either side, fading. The line itself is opaque, so it is the same green on any picture.
class BoxGlow extends Control:
	## Strength by distance from the line, in texels.
	const _HALO: Array[float] = [0.6, 0.35, 0.18, 0.08]

	## How lit the whole inside is, 0 to 1.
	var flash: float = 0.0:
		set(value):
			flash = value
			queue_redraw()

	func _init() -> void:
		var add := CanvasItemMaterial.new()
		add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		material = add

	func _draw() -> void:
		var box := Rect2(Vector2.ZERO, size)
		if flash > 0.0:
			draw_rect(box, Palette.with_alpha(_GREEN, flash))
		draw_style_box(_BOX, box)
		for i: int in _HALO.size():
			for away: int in [i + 1, -i - 1]:
				_outline(box.grow(away), Palette.with_alpha(_GREEN, _HALO[i]))

	func _outline(r: Rect2, color: Color) -> void:
		if minf(r.size.x, r.size.y) < 2.0:
			return
		draw_rect(Rect2(r.position, Vector2(r.size.x, 1)), color)
		draw_rect(Rect2(r.position.x, r.end.y - 1.0, r.size.x, 1), color)
		draw_rect(Rect2(r.position.x, r.position.y + 1.0, 1, r.size.y - 2.0), color)
		draw_rect(Rect2(r.end.x - 1.0, r.position.y + 1.0, 1, r.size.y - 2.0), color)


## The cross that aims at the animal: four arms round an open middle, green with a dark
## edge so it reads on any picture. The node is at the pixel aimed at.
class Reticle extends Node2D:
	const _GAP: int = 3
	const _ARM: int = 7

	func _draw() -> void:
		for grown: int in [1, 0]:
			var color: Color = Palette.SHADOW if grown == 1 else Palette.P15
			for arm: Rect2 in [Rect2(-_GAP - _ARM, 0, _ARM, 1), Rect2(_GAP + 1, 0, _ARM, 1),
					Rect2(0, -_GAP - _ARM, 1, _ARM), Rect2(0, _GAP + 1, 1, _ARM)]:
				draw_rect(arm.grow(grown), color)
