class_name TutorialStrip
extends MarginContainer

## The FTUE's panel: one wrapped line of copy at bottom-centre with an optional
## mouse glyph leading it, and the hold-to-skip button in its own row below, which
## only shows while the pointer is around the panel. It knows how to look and where to
## stand; what it says and when is TutorialController's.
##
## Built in code, not a .tscn: the layout is driven by whatever line it is given.

## The skip button was held to the end of its sweep.
signal skip_held_out
## The panel itself was clicked. The click goes no further.
signal card_clicked

const _FRAME_STYLEBOX: StyleBox = preload("res://resources/ui/styleboxes/frame_border.tres")

## Which mouse button a step's line asks for, by the step's `click` tag. The two
## glyphs are the same 16px mouse with a different button cut out of it, so left
## and right are told apart by SHAPE and not by a label — which is the point: the
## copy already says "click" or "right click" in words, in a language the player
## may be reading at speed, and the glyph is the part that survives skimming.
const _CLICK_ICONS: Dictionary = {
	&"left": preload("res://assets/sprites/UX/icons/click.tres"),
	&"right": preload("res://assets/sprites/UX/icons/rightclick.tres"),
}

## Trails a line that a click moves on from.
const _NEXT_ICON: Texture2D = preload("res://assets/sprites/UX/icons/chevron_left.tres")

## Air between the glyph and the copy it belongs to.
const _CLICK_GAP: int = 5

## Strip geometry, in logical pixels (the viewport is window/N — see
## DisplayManager — so 200 is a fixed fraction of nothing; it is simply a
## readable measure at 8px Tiny5). Height comes from the content, not from here:
## Spanish runs ~25% longer and the copy wraps, so a pinned height would clip it.
const _STRIP_WIDTH: float = 200.0
const _STRIP_MARGIN_BOTTOM: float = 8.0
## Clear air between the strip and the skip button under it.
const _SKIP_GAP: float = 5.0
## Clear air between the strip and the page it docks beside while the book is
## open. Centred, the strip covered the shop row: at 360x202 (1440x810 windowed)
## the flora row ends at y 176 and the strip starts at 141, and the 26 px below
## the row cannot hold the strip and the skip button — so down was measured out,
## and sideways is the free axis. Which side follows the SPREAD: on the bitácora
## the strip clears the LEFT page (the species the player is reading), on the
## resources spread the RIGHT page (the shop).
const _DOCK_GAP: float = 2.0
## How fast the strip slides to a new dock, as an exponential rate per second.
## ~0.3 s to arrive: slow enough to read as the panel stepping aside.
const _DOCK_SPEED: float = 12.0

const FADE: float = 0.15

## Characters a second a line types in at: over twice reading speed
## (TutorialController._DWELL_PER_CHAR), so the eye never waits for it.
const TYPE_SPEED: float = 48.0

## How long the skip button has to be held down. Long enough that a stray click
## on a button parked in the middle of the screen cannot end the FTUE, short
## enough that a player who means it doesn't wonder whether it's broken.
const _SKIP_HOLD: float = 1.1
## Release drains the bar this many times faster than holding fills it: fast
## enough to read as "let go and it's off", slow enough to be seen happening.
const _SKIP_DECAY: float = 4.0
## How long the skip button stays after the pointer leaves, and how far around the
## panel and the button still counts as being there.
const _SKIP_LINGER: float = 1.5
const _SKIP_REACH: float = 8.0

var _panel: Control
var _label: Label
## Characters of the line typed so far. The label shows them all once it is done.
var _typed: float = 0.0
## The mouse glyph leading the copy, shown only on steps that ask for a click.
var _click_glyph: TextureRect
## The arrow trailing a line that waits for nothing but a click.
var _next_glyph: TextureRect
var _skip_button: Button
## The sweep that fills the skip button while it is held.
var _skip_fill: NinePatchRect
var _skip_held: bool = false
var _skip_hold: float = 0.0
## Seconds the skip button has left to be shown.
var _skip_shown: float = 0.0
## False between leave() and the next line: the panel is not there to be clicked or hovered.
var _present: bool = true
## Where the pointer was when the strip came up, INF once it has moved or clicked.
## The language boxes are where the strip stands, so the click that picked one leaves
## it on the card.
var _rested_at: Vector2 = Vector2.ZERO
var _seen_pointer: bool = false
## Where the pointer is. A test puts it somewhere.
var _pointer_at: Callable = func() -> Vector2: return get_viewport().get_mouse_position()

## The strip's centre x as it slides, or -1 before the first frame.
var _dock_x: float = -1.0


# In _ready and not _init: the glyph reads the theme, which needs the tree.
func _ready() -> void:
	# Layout is containers all the way down, deliberately: the strip's HEIGHT is
	# whatever the wrapped copy needs, and that changes with the locale (Spanish
	# runs ~25% longer and wraps to a second line). Pinning the rect and
	# computing the height by hand is the documented way this project has
	# clipped copy before; a PanelContainer sized by its content cannot.
	name = "StripAnchor"
	# And offsets: inside the tree, set_anchors_preset alone keeps the current (empty) rect.
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# IGNORE on every wrapper — these cover the whole screen, and a STOP here
	# would swallow the click-to-move input across the entire window.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override(&"margin_bottom", int(_STRIP_MARGIN_BOTTOM))

	var column := VBoxContainer.new()
	column.name = "Column"
	column.alignment = BoxContainer.ALIGNMENT_END
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# The gap between the strip and the skip button below it. They are separate
	# objects — one is the tutorial talking, the other is a control that ends it —
	# and touching edges would read as one widget.
	column.add_theme_constant_override(&"separation", int(_SKIP_GAP))
	add_child(column)

	_panel = PanelContainer.new()
	_panel.name = "Strip"
	_panel.custom_minimum_size = Vector2(_STRIP_WIDTH, 0)
	_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_panel.gui_input.connect(_on_panel_input)
	column.add_child(_panel)

	# The two-node fill + frame pattern: PanelContainer's own `panel` stylebox
	# from the global theme is the solid fill, and this see-through outline
	# overlays it. PanelContainer stretches every child to the content rect, so
	# the frame tracks the strip's size for free.
	var frame := Panel.new()
	frame.name = "Frame"
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_theme_stylebox_override(&"panel", _FRAME_STYLEBOX)
	_panel.add_child(frame)

	var content := MarginContainer.new()
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side: String in ["left", "right"]:
		content.add_theme_constant_override(StringName("margin_" + side), 6)
	for side: String in ["top", "bottom"]:
		content.add_theme_constant_override(StringName("margin_" + side), 5)
	_panel.add_child(content)

	# A row, not a bare Label, so the mouse glyph sits BESIDE the copy and the copy
	# still wraps in what is left. Leading the line rather than trailing it: the
	# glyph is what the instruction is about, and it has to be seen before the
	# sentence is read, not after.
	var row := HBoxContainer.new()
	row.name = "Row"
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override(&"separation", _CLICK_GAP)
	content.add_child(row)

	# One node reused across steps, its texture swapped per step — a strip that
	# rebuilt its children per line would relayout the panel mid-fade.
	_click_glyph = PixelUI.make_icon_sized(_CLICK_ICONS[&"left"])
	_click_glyph.name = "ClickGlyph"
	_click_glyph.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_click_glyph.visible = false
	row.add_child(_click_glyph)

	_label = Label.new()
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# The line is laid out whole and uncovered, so typing neither rewraps it nor grows
	# the panel.
	_label.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING
	# The label takes the row's slack, so the copy wraps against the strip's width
	# minus the glyph rather than pushing the glyph off the panel.
	_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_label)
	# The glyphs are white masks (the UX atlas convention), so they take the
	# copy's own colour from the theme — one font_color edit moves both.
	_click_glyph.self_modulate = _label.get_theme_color(&"font_color", &"Label")

	_next_glyph = PixelUI.make_icon_sized(_NEXT_ICON)
	_next_glyph.name = "NextGlyph"
	_next_glyph.flip_h = true
	_next_glyph.size_flags_vertical = Control.SIZE_SHRINK_END
	_next_glyph.self_modulate = _click_glyph.self_modulate
	_next_glyph.visible = false
	row.add_child(_next_glyph)

	# The skip button is the column's second row, under the strip and clear of
	# it. Inside the PANEL it drove the panel's width and added a row of height
	# to every step; as a sibling BELOW the panel it does neither — the strip
	# keeps its 200px minimum and shrinks to centre, so a button wider or
	# narrower than the copy cannot resize it.
	_skip_button = Button.new()
	_skip_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_skip_button.name = "Skip"
	_skip_button.text = "UI_SKIP_TUTORIAL"
	_skip_button.focus_mode = Control.FOCUS_NONE
	_skip_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Held, not pressed: `pressed` is not wired at all, so there is no single
	# click anywhere in this UI that can end the FTUE. button_down starts the
	# fill, and anything that ends the press — releasing, or dragging off the
	# button — drains it.
	_skip_button.button_down.connect(_on_skip_down)
	_skip_button.button_up.connect(_on_skip_up)
	_skip_button.mouse_exited.connect(_on_skip_up)
	column.add_child(_skip_button)

	# The fill is a CHILD of the button, so it draws after the button's own
	# background AND after its text — hence the alpha, which lets the label stay
	# readable under the sweep. Sized per frame in update_skip_fill.
	_skip_fill = PixelUI.make_solid_ninepatch(Palette.with_alpha(Palette.ACCENT, 0.45))
	_skip_fill.name = "SkipFill"
	_skip_fill.visible = false
	_skip_button.add_child(_skip_fill)

	_panel.modulate.a = 0.0
	_skip_button.modulate.a = 0.0


## Put a line up, to be typed in (tick_typing); one that is up already stays as it is.
## `key` is a TRANSLATION KEY assigned verbatim, so the label
## re-translates itself if the locale changes. `tag` names the mouse button the
## line asks for (_CLICK_ICONS), or `&""` for none; `passes` marks a line that a
## click moves on from.
func show_line(key: String, tag: StringName, passes: bool = false) -> void:
	_present = true
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	if _label.text != key:
		_label.text = key
		_typed = 0.0
		_label.visible_characters = 0
	_next_glyph.visible = passes
	_show_next()
	_click_glyph.visible = _CLICK_ICONS.has(tag)
	if _click_glyph.visible:
		var tex: Texture2D = _CLICK_ICONS[tag]
		_click_glyph.texture = tex
		# make_icon_sized pinned the minimum to the texture it was BUILT with, and
		# this node outlives that texture — a glyph authored at another size would
		# otherwise be squeezed into the first one's box.
		_click_glyph.custom_minimum_size = tex.get_size()


func tick_typing(delta: float) -> void:
	if not is_typing():
		return
	_typed += delta * TYPE_SPEED
	if _typed >= tr(_label.text).length():
		finish_typing()
	else:
		_label.visible_characters = int(_typed)


func is_typing() -> bool:
	return _label.visible_characters >= 0


func finish_typing() -> void:
	_label.visible_characters = -1
	_show_next()


# The arrow keeps its place while the line types, so the copy does not shift when it shows.
func _show_next() -> void:
	_next_glyph.modulate.a = 0.0 if is_typing() else 1.0


## The next line is not due until the player is done with something else. Faded out, the
## panel would still take the clicks meant for what is under it.
func leave() -> void:
	_present = false
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE


func is_present() -> bool:
	return _present


## The panel on screen. Its LAYOUT rect, whatever its alpha.
func panel_rect() -> Rect2:
	return _panel.get_global_rect()


## The top edge of the panel, in screen pixels. Its LAYOUT rect, whatever its alpha.
func panel_top() -> float:
	return _panel.get_global_rect().position.y


## TWEEN_PAUSE_PROCESS keeps the fade running while the journal holds the tree
## paused — the journal step ends inside that pause.
func fade_to(target: float) -> void:
	var t := create_tween()
	t.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	t.tween_property(_panel, "modulate:a", target, FADE)


func _on_panel_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click != null and click.pressed \
			and click.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		_panel.accept_event()
		_seen_pointer = true
		_rested_at = Vector2.INF
		card_clicked.emit()


# --- Docking ----------------------------------------------------------------

## Slide the column so its centre heads for `target` (screen x).
func dock_at(target: float, delta: float) -> void:
	var view_w: float = get_viewport().get_visible_rect().size.x
	if _dock_x < 0.0:
		_dock_x = target
	_dock_x = lerpf(_dock_x, target, 1.0 - exp(-_DOCK_SPEED * delta))
	if absf(_dock_x - target) < 0.5:
		_dock_x = target
	# Whole pixels: the column is centred between the two margins, so a centre
	# at c needs one margin of |2c - w| on the side it moves away from.
	var c: float = roundf(_dock_x)
	var left: int = int(maxf(0.0, 2.0 * c - view_w))
	var right: int = int(maxf(0.0, view_w - 2.0 * c))
	# An unchanged theme constant is not re-set: each set is a relayout.
	if get_theme_constant(&"margin_left") != left:
		add_theme_constant_override(&"margin_left", left)
	if get_theme_constant(&"margin_right") != right:
		add_theme_constant_override(&"margin_right", right)


## The strip's centre x beside an open book: clear of the left page on the
## bitácora, clear of the right page on the resources spread. A page with no
## rect (no journal scene) keeps it centred; the result never puts the strip
## off either edge of the screen.
static func dock_center(view_w: float, on_bitacora: bool, left_page: Rect2,
		right_page: Rect2) -> float:
	var half: float = _STRIP_WIDTH * 0.5
	var page: Rect2 = left_page if on_bitacora else right_page
	if page.size.x <= 0.0:
		return view_w * 0.5
	var c: float = page.end.x + _DOCK_GAP + half if on_bitacora \
			else page.position.x - _DOCK_GAP - half
	return clampf(c, half, maxf(view_w - half, half))


# --- Hold to skip -----------------------------------------------------------

## Show the skip button while the pointer is on or around the strip, and for a moment
## after, once it has moved; it takes no clicks while hidden. Its row keeps its place, so the panel does
## not move when it appears.
func tick_skip_reveal(delta: float) -> void:
	var at: Vector2 = _pointer_at.call()
	if not _seen_pointer:
		_seen_pointer = true
		_rested_at = at
	elif at != _rested_at:
		_rested_at = Vector2.INF
	var near: bool = _present and _rested_at == Vector2.INF and _panel.get_global_rect().merge(_skip_button.get_global_rect()) \
			.grow(_SKIP_REACH).has_point(at)
	_skip_shown = _SKIP_LINGER if (near or _skip_held) else maxf(_skip_shown - delta, 0.0)
	var shown: bool = _skip_shown > 0.0
	_skip_button.mouse_filter = Control.MOUSE_FILTER_STOP if shown else Control.MOUSE_FILTER_IGNORE
	_skip_button.modulate.a = move_toward(_skip_button.modulate.a, float(shown), delta / FADE)


func _on_skip_down() -> void:
	_skip_held = true


func _on_skip_up() -> void:
	_skip_held = false


## Fills while held, drains when not, fires at full. Driven per frame rather
## than from a tween so that letting go mid-hold resumes from where the bar
## actually is instead of restarting an animation.
func tick_skip_hold(delta: float) -> void:
	if _skip_held:
		_skip_hold = minf(_skip_hold + delta, _SKIP_HOLD)
	elif _skip_hold > 0.0:
		_skip_hold = maxf(_skip_hold - delta * _SKIP_DECAY, 0.0)
	update_skip_fill()
	if _skip_held and _skip_hold >= _SKIP_HOLD:
		skip_held_out.emit()


## Its own step because the fill is sized off the button's live rect, which is only
## final after a layout pass: preview_tutorial_strip.gd calls it on a held frame.
func update_skip_fill() -> void:
	var ratio: float = _skip_hold / _SKIP_HOLD
	_skip_fill.visible = ratio > 0.0
	if not _skip_fill.visible:
		return
	# round(), not a fractional width: the fill is a 9-sliced pixel sprite and a
	# half-texel edge on it resamples into a blurred column. The bar therefore
	# advances in whole pixels, which at this size is ~60 steps.
	_skip_fill.size = Vector2(roundf(_skip_button.size.x * ratio), _skip_button.size.y)
