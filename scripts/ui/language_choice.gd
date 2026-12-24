class_name LanguageChoice
extends HBoxContainer

## The title screen's language boxes: which locale the session runs in, asked
## before the cinematic (TitleIntro owns when; this owns the asking). The scene
## authors one Panel per locale so they render styled in the editor, and _ready
## fills them from LocaleManager.SUPPORTED so the list has exactly one home. A
## box's text is LITERAL: "español" is not a translation of "english", both are
## printed at once and each is written in the language it selects.
##
## The container stays opaque and the BOXES carry the alpha: the proximity ramp is
## per box, and the container's own modulate is for the one fade-out in close().

## The player picked a language; the locale code.
signal chosen(locale: String)

## Alpha a language box settles to when the mouse is far away. Much higher than
## the old "click to begin" prompt's 0.08: that prompt was a whisper because it
## only said "press anything", whereas these boxes carry a decision the player
## has to READ before acting. At rest both must be legible, not hinted.
@export_range(0.0, 1.0, 0.01) var min_alpha: float = 0.45
## Alpha a language box reaches when the mouse is on top of it.
@export_range(0.0, 1.0, 0.01) var max_alpha: float = 1.0
## Floor alpha for the box matching the locale saved from a previous session, so
## the last choice reads as pre-selected without being pre-clicked. Must sit
## between min_alpha and max_alpha to show at all: at or below the floor it is
## inert, at the max it is indistinguishable from a hover.
@export_range(0.0, 1.0, 0.01) var preselect_alpha: float = 0.7
## Distance from a box at which intensity bottoms out at min_alpha.
## Measured in the project's base-resolution units (stretch=canvas_items over a
## 480x270 viewport), NOT physical pixels — so this spans the on-screen space
## regardless of window size.
##
## Sized to the GAP BETWEEN the boxes, not to the screen. They sit 8px apart, so
## the old screen-spanning 200 put the far box within ~27% of the ramp while the
## near one was at 100% — both read as lit and the hover stopped meaning
## anything. At 60, hovering one leaves the other close to its floor.
@export var falloff_px: float = 60.0
## Exponential smoothing rate for the intensity ramp (higher = snappier follow).
@export var track_speed: float = 10.0

## Frame overlaid on the box matching the previously-saved locale. A separate
## authored stylebox rather than a tint: modulating the normal frame would
## multiply two palette colours into one that is in neither (see the Color
## Palette rule in CLAUDE.md). Alpha is the other pre-selection signal, and alpha
## is free.
const _FRAME_ACCENT: StyleBox = preload("res://resources/ui/styleboxes/frame_accent.tres")

# The two language boxes, in LocaleManager.SUPPORTED order.
var _boxes: Array[Panel] = []
# Index of the box the player is aiming at with the KEYBOARD / joypad, or -1 when
# they're using the mouse. Kept apart from the mouse ramp because the two are
# different intents: proximity is continuous and advisory, a d-pad highlight is
# discrete and commits on ui_accept. Mouse motion hands control back (-1).
var _highlight: int = -1
# Index of the box matching the saved locale, or -1 on a first-ever launch.
var _preselected: int = -1


func _ready() -> void:
	set_process(false)
	var supported: Array[Dictionary] = LocaleManager.SUPPORTED
	for i: int in range(get_child_count()):
		var box := get_child(i) as Panel
		if box == null:
			continue
		if i >= supported.size():
			# More boxes authored than locales shipped: drop the extra rather than
			# leaving a box that selects nothing.
			box.visible = false
			continue
		_boxes.append(box)
		box.modulate.a = 0.0
		(box.get_node(^"Stack/Name") as Label).text = String(supported[i]["native"])
		(box.get_node(^"Stack/Flag") as TextureRect).texture = \
			load(String(supported[i]["flag"])) as Texture2D
	if _boxes.size() < supported.size():
		push_warning("LanguageChoice: %d locales shipped but only %d boxes authored in %s."
			% [supported.size(), _boxes.size(), get_path()])

	# Mark the previous session's pick. Purely a floor alpha + a different frame;
	# it is NOT pre-clicked, because the player asked to be asked every launch.
	_preselected = _index_of_locale(LocaleManager.saved_locale())
	if _preselected >= 0:
		(_boxes[_preselected].get_node(^"Frame") as Panel) \
			.add_theme_stylebox_override(&"panel", _FRAME_ACCENT)


func _index_of_locale(code: String) -> int:
	if code.is_empty():
		return -1
	for i: int in range(mini(_boxes.size(), LocaleManager.SUPPORTED.size())):
		if LocaleManager.SUPPORTED[i]["code"] == code:
			return i
	return -1


## Start answering the pointer. The boxes begin at alpha 0 and _process lerps each
## one up to its resting level, a ~0.3 s fade-in: set straight to min_alpha they
## popped fully formed on the frame the loading overlay finished fading.
func open() -> void:
	set_process(true)


## The choice is made. Both boxes fade together: singling out the picked one would
## only delay the cinematic.
func close() -> void:
	set_process(false)
	var fade: Tween = create_tween()
	fade.tween_property(self, "modulate:a", 0.0, 0.25) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	fade.tween_callback(hide)


# Drive each box's alpha from how close the mouse is to THAT box: max_alpha inside
# it, min_alpha at falloff_px or beyond. Distance is measured to the box's rect (0
# when inside) so the whole box is the target, not just its centre. Exponential
# smoothing keeps the ramp from snapping/jittering as the cursor moves.
#
# Running it per box is what makes the two read as a CHOICE: approaching one
# lights it while the other stays dim, so which one you are about to commit to is
# legible before you click.
func _process(delta: float) -> void:
	var k: float = 1.0 - exp(-track_speed * delta)
	for i: int in range(_boxes.size()):
		var box: Panel = _boxes[i]
		var target: float
		if _highlight >= 0:
			# Keyboard/joypad is driving: proximity is meaningless, so the
			# highlighted box is simply lit and the rest are floored.
			target = max_alpha if i == _highlight else min_alpha
		else:
			var rect: Rect2 = box.get_global_rect()
			var m: Vector2 = box.get_global_mouse_position()
			var closest := Vector2(
				clampf(m.x, rect.position.x, rect.end.x),
				clampf(m.y, rect.position.y, rect.end.y)
			)
			# Linear ramp: intensity falls off evenly with distance from the box.
			var t: float = clampf(m.distance_to(closest) / maxf(falloff_px, 1.0), 0.0, 1.0)
			target = lerpf(max_alpha, min_alpha, t)
		if i == _preselected:
			target = maxf(target, preselect_alpha)
		box.modulate.a = lerpf(box.modulate.a, target, k)


## Handed over by TitleIntro, which swallows all input meanwhile. Two ways in, so
## the boxes can be reached without a mouse:
##   mouse    — a press inside a box picks it; a press anywhere else does nothing
##   keyboard — ui_left/ui_right move the highlight, ui_accept commits it
## Mouse MOTION hands control back to proximity by clearing the highlight, so the
## two schemes can't both claim to be "the selected one" at once.
func handle_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_highlight = -1
		return

	var click := event as InputEventMouseButton
	if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
		var at: Vector2 = click.global_position
		for i: int in range(_boxes.size()):
			if _boxes[i].get_global_rect().has_point(at):
				_pick(i)
				return
		return

	if _boxes.is_empty():
		return
	if event.is_action_pressed(&"ui_left"):
		_highlight = 0 if _highlight < 0 else posmod(_highlight - 1, _boxes.size())
	elif event.is_action_pressed(&"ui_right"):
		_highlight = (maxi(_highlight, 0) + 1) % _boxes.size()
	elif event.is_action_pressed(&"ui_accept"):
		# Nothing highlighted yet: fall back to the previous session's pick, else
		# the first box. Pressing Enter should never be a no-op here.
		_pick(_highlight if _highlight >= 0 else maxi(_preselected, 0))


func _pick(index: int) -> void:
	if index >= 0 and index < _boxes.size():
		chosen.emit(String(LocaleManager.SUPPORTED[index]["code"]))
