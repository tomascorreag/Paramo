class_name CameraTrapViewer
extends CanvasLayer

## The pictures on one camera trap's card, over a paused world.
##
##     camera trap                            x
##     [            the photograph            ]
##     páramo rabbit · day 3 · 02:40
##     photo: <who took it>, CC BY 4.0
##     [][][][]                <- the card, oldest first; gold dot = not seen yet
##
## Showing a picture is what marks it seen. It opens on the OLDEST new one, so
## stepping right walks through everything that happened since the last visit;
## with nothing new it opens on the latest.
##
## The credit line is not decoration: the photographs are CC BY, which ships on
## the condition that the photographer is named. THIRD-PARTY-NOTICES.md has the
## full record.
##
## The photograph is the one thing here drawn with LINEAR filtering. It is a
## photograph at window resolution, not art on the pixel grid.
##
## Sits AFTER FieldJournal in gameplay_base: _input runs last-node-first, so
## Space and Esc close this before the journal or the pause menu see them.

const GROUP: StringName = &"camera_trap_viewer"

const PHOTO_SIZE := Vector2(256, 144)
const THUMB_SIZE := Vector2(19, 12)
const THUMB_GAP: int = 2
const PAD: int = 8
## Wide enough for the photo, tall enough for every row under it.
const PANEL_SIZE := Vector2(272, 217)

const _DIM_ALPHA: float = 0.6

var _trap: CameraTrap
var _index: int = -1
# The picture on screen was new when it came up. Kept apart from its `seen`,
# which is already true by the time the tag is drawn.
var _showing_new: bool = false

var _panel: Panel
var _photo: TextureRect
var _empty: Label
var _new_tag: Label
var _stamp: Label
var _credit: Label
var _thumbs: Control


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = UILayers.CAMERA_TRAP
	add_to_group(GROUP)
	visible = false
	_build()
	get_viewport().size_changed.connect(_fit)


# The view is only 480x270 when the window fills the monitor: the scale N comes
# from the SCREEN, so a smaller window sees fewer texels (1080p window on a 1440p
# monitor: 384x216, shorter than this panel). Same answer as FieldJournal.fit_to:
# draw at M/N, M the largest whole scale that fits, so texels stay whole.
func _fit() -> void:
	var view: Vector2 = _panel.get_viewport_rect().size
	var n: int = maxi(1, roundi(get_viewport().get_final_transform().get_scale().x))
	var m: int = fit_scale(view * float(n), n)
	_panel.scale = Vector2.ONE * (float(m) / float(n))
	_panel.position = ((view - PANEL_SIZE * _panel.scale) * 0.5 * float(n)).floor() / float(n)


## Device pixels per panel texel in a window of `device` pixels at world scale `n`.
static func fit_scale(device: Vector2, n: int) -> int:
	return clampi(mini(floori(device.x / PANEL_SIZE.x), floori(device.y / PANEL_SIZE.y)), 1, n)


func is_open() -> bool:
	return _trap != null


func open(trap: CameraTrap) -> void:
	if trap == null or is_open() or PauseMenu.is_blocking():
		return
	_trap = trap
	visible = true
	_fit()
	get_tree().paused = true
	_select(_opening_index())


func close() -> void:
	if not is_open():
		return
	_trap = null
	_index = -1
	visible = false
	get_tree().paused = false


# Leaving the tree open (quit to title reloads the scene) must not leave the
# next scene paused.
func _exit_tree() -> void:
	close()


func _opening_index() -> int:
	for i in _trap.captures.size():
		if not bool(_trap.captures[i]["seen"]):
			return i
	return _trap.captures.size() - 1


func _input(event: InputEvent) -> void:
	if not is_open() or PauseMenu.is_blocking():
		return
	if event.is_action_pressed(&"pause") or event.is_action_pressed(&"toggle_journal"):
		get_viewport().set_input_as_handled()
		close()
	elif event.is_action_pressed(&"ui_left"):
		get_viewport().set_input_as_handled()
		_step(-1)
	elif event.is_action_pressed(&"ui_right"):
		get_viewport().set_input_as_handled()
		_step(1)


func _step(by: int) -> void:
	var to: int = clampi(_index + by, 0, _trap.captures.size() - 1)
	if to != _index:
		_select(to)


## Show picture `i` (-1 = the card is empty).
func _select(i: int) -> void:
	_index = i
	_showing_new = false
	if i >= 0:
		var capture: Dictionary = _trap.captures[i]
		_showing_new = not bool(capture["seen"])
		_trap.mark_seen(capture)
		_photo.texture = (capture["photo"] as TrapPhotoData).texture
	_refresh()


func _refresh() -> void:
	if not is_open():
		return
	var has: bool = _index >= 0
	_photo.visible = has
	_empty.visible = not has
	_new_tag.visible = _showing_new
	_stamp.text = stamp_for(_trap.captures[_index]) if has else ""
	_credit.text = credit_for(_trap.captures[_index]) if has else ""
	_rebuild_thumbs()


## "páramo rabbit · day 3 · 02:40".
func stamp_for(capture: Dictionary) -> String:
	var minutes: int = int(float(capture["time"]) * 24.0 * 60.0) % (24 * 60)
	return tr("UI_TRAP_STAMP").format([
		tr(String((capture["species"] as AnimalSpeciesData).name_key)),
		int(capture["day"]),
		"%02d:%02d" % [minutes / 60, minutes % 60],
	])


func credit_for(capture: Dictionary) -> String:
	return tr("UI_TRAP_CREDIT").format([(capture["photo"] as TrapPhotoData).credit])


# These lines are finished sentences, so a Label cannot re-translate them.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_refresh()


# --- Building ---------------------------------------------------------------

func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Palette.with_alpha(Palette.PANEL_BG, _DIM_ALPHA)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	# Full-rect and STOP: it also keeps clicks off the HUD underneath.
	dim.gui_input.connect(func(e: InputEvent) -> void:
		var click := e as InputEventMouseButton
		if click != null and click.pressed \
				and click.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			close())
	add_child(dim)

	_panel = Panel.new()
	_panel.size = PANEL_SIZE
	add_child(_panel)
	var frame := Panel.new()
	frame.add_theme_stylebox_override(&"panel", preload("res://resources/ui/styleboxes/frame_border.tres"))
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(frame)

	var y: float = 5.0
	_label("UI_TRAP_TITLE", Vector2(PAD, y), PHOTO_SIZE.x - 16.0)
	var x_btn := Button.new()
	x_btn.text = "x"
	x_btn.flat = true
	x_btn.focus_mode = Control.FOCUS_NONE
	x_btn.position = Vector2(PANEL_SIZE.x - 18.0, 3.0)
	x_btn.size = Vector2(14, 14)
	x_btn.pressed.connect(close)
	_panel.add_child(x_btn)

	y = 18.0
	var well := ColorRect.new()
	well.color = Palette.SURFACE
	well.position = Vector2(PAD, y)
	well.size = PHOTO_SIZE
	well.clip_contents = true
	_panel.add_child(well)
	_photo = TextureRect.new()
	_photo.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_photo.size = PHOTO_SIZE
	well.add_child(_photo)
	_empty = _label("UI_TRAP_EMPTY", Vector2(PAD, y + 66.0), PHOTO_SIZE.x, Palette.TEXT_DIM)
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_new_tag = _label("UI_TRAP_NEW", Vector2(PAD, y + 2.0), PHOTO_SIZE.x - 5.0, Palette.ACCENT)
	_new_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_new_tag.add_theme_color_override(&"font_shadow_color", Palette.SHADOW)
	_new_tag.add_theme_constant_override(&"shadow_offset_x", 1)
	_new_tag.add_theme_constant_override(&"shadow_offset_y", 1)

	y += PHOTO_SIZE.y + 3.0
	_stamp = _label("", Vector2(PAD, y), PHOTO_SIZE.x)
	_credit = _label("", Vector2(PAD, y + 11.0), PHOTO_SIZE.x, Palette.TEXT_DIM)
	_thumbs = Control.new()
	_thumbs.position = Vector2(PAD, PANEL_SIZE.y - PAD - THUMB_SIZE.y)
	_thumbs.size = Vector2(PHOTO_SIZE.x, THUMB_SIZE.y)
	_thumbs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(_thumbs)


func _label(key: String, at: Vector2, width: float, color: Color = Palette.TEXT) -> Label:
	var l := Label.new()
	l.text = key
	l.position = at
	l.size = Vector2(width, 10)
	l.add_theme_color_override(&"font_color", color)
	_panel.add_child(l)
	return l


func _rebuild_thumbs() -> void:
	for c: Node in _thumbs.get_children():
		_thumbs.remove_child(c)
		c.queue_free()
	for i in _trap.captures.size():
		var capture: Dictionary = _trap.captures[i]
		var t := TextureRect.new()
		t.texture = (capture["photo"] as TrapPhotoData).texture
		t.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		t.stretch_mode = TextureRect.STRETCH_SCALE
		t.position = Vector2(i * (THUMB_SIZE.x + THUMB_GAP), 0)
		t.size = THUMB_SIZE
		t.mouse_filter = Control.MOUSE_FILTER_STOP
		t.gui_input.connect(_on_thumb_input.bind(i))
		if i == _index:
			# A gold card one texel bigger behind it; frame_accent's rounded
			# corners would cover most of a 19x12 picture.
			var edge := ColorRect.new()
			edge.color = Palette.ACCENT
			edge.position = t.position - Vector2.ONE
			edge.size = THUMB_SIZE + Vector2(2, 2)
			edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_thumbs.add_child(edge)
		_thumbs.add_child(t)
		if i != _index and not bool(capture["seen"]):
			t.add_child(_new_dot())


func _on_thumb_input(event: InputEvent, i: int) -> void:
	var click := event as InputEventMouseButton
	if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
		# Deferred: selecting rebuilds the row, this thumbnail included.
		_select.call_deferred(i)


func _new_dot() -> Control:
	var edge := ColorRect.new()
	edge.color = Palette.SHADOW
	edge.position = Vector2(THUMB_SIZE.x - 5.0, 0)
	edge.size = Vector2(5, 5)
	edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dot := ColorRect.new()
	dot.color = Palette.ACCENT
	dot.position = Vector2(1, 1)
	dot.size = Vector2(3, 3)
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	edge.add_child(dot)
	return edge
