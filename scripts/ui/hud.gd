class_name HUD
extends CanvasLayer

## The two corner buttons, pause and journal.

## Modals the corner buttons drive, wired by NodePath on the HUD instance in
## gameplay_base.tscn (../PauseMenu, ../FieldJournal). Direct typed refs — no group
## traversal or stringly-typed dispatch. Null-guarded so a standalone hud.tscn
## (no siblings) doesn't crash.
@export var pause_menu: PauseMenu
@export var field_journal: FieldJournal

@onready var _pause_button: Button = %PauseButton
@onready var _journal_button: Button = %JournalButton
var _pause_bars: Array[NinePatchRect] = []


func _ready() -> void:
	# TitleIntro finds and hides the HUD via this group for the duration of the
	# opening cinematic (see title_intro.gd _gate_gameplay_ux), so it isn't
	# visible over the pre-title lake shot.
	add_to_group(&"hud")
	_setup_pause_button()
	_setup_journal_button()


func _setup_pause_button() -> void:
	# Frameless: two solid-sprite bars form the pause glyph directly on the button.
	var empty := StyleBoxEmpty.new()
	for state: StringName in [&"normal", &"hover", &"pressed", &"focus"]:
		_pause_button.add_theme_stylebox_override(state, empty)
	_pause_bars.clear()
	for x: int in [3, 9]:
		var bar := PixelUI.make_solid_ninepatch(Palette.TEXT)
		bar.position = Vector2(x, 3)
		bar.size = Vector2(4, 10)
		_pause_button.add_child(bar)
		_pause_bars.append(bar)
	_pause_button.mouse_entered.connect(_tint_pause_bars.bind(Palette.ACCENT))
	_pause_button.mouse_exited.connect(_tint_pause_bars.bind(Palette.TEXT))
	_pause_button.pressed.connect(func() -> void:
		if pause_menu != null:
			pause_menu.toggle()
	)


func _tint_pause_bars(c: Color) -> void:
	for bar in _pause_bars:
		bar.self_modulate = c


func _setup_journal_button() -> void:
	# Frameless, mirroring the pause button; the journal glyph is the icon sprite
	# (pause uses two drawn bars). Opens the FieldJournal (bottom-right, left of pause).
	var empty := StyleBoxEmpty.new()
	for state: StringName in [&"normal", &"hover", &"pressed", &"focus"]:
		_journal_button.add_theme_stylebox_override(state, empty)
	var icon := PixelUI.make_icon_fill(preload("res://assets/sprites/UX/icons/journal.tres"))
	icon.self_modulate = Palette.TEXT
	_journal_button.add_child(icon)
	_journal_button.mouse_entered.connect(func() -> void: icon.self_modulate = Palette.ACCENT)
	_journal_button.mouse_exited.connect(func() -> void: icon.self_modulate = Palette.TEXT)
	_journal_button.pressed.connect(func() -> void:
		if field_journal != null:
			field_journal.toggle()
	)
