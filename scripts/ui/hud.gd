class_name HUD
extends CanvasLayer

## The two corner buttons: pause top-left, journal bottom-left.

const _JOURNAL_ICON: Texture2D = preload("res://assets/sprites/UX/icons/journal.tres")
const _PAUSE_ICON: Texture2D = preload("res://assets/sprites/UX/icons/pause.tres")

## How far a hovered icon rises, in logical pixels; pressing drops it back.
## Movement and not a tint: the icons are painted in palette colours, and a
## modulate would mix ones the palette doesn't have.
const _HOVER_LIFT: float = 2.0

## Modals the corner buttons drive, wired by NodePath on the HUD instance in
## gameplay_base.tscn (../PauseMenu, ../FieldJournal). Direct typed refs — no group
## traversal or stringly-typed dispatch. Null-guarded so a standalone hud.tscn
## (no siblings) doesn't crash.
@export var pause_menu: PauseMenu
@export var field_journal: FieldJournal

@onready var _pause_button: Button = %PauseButton
@onready var _journal_button: Button = %JournalButton


func _ready() -> void:
	# TitleIntro finds and hides the HUD via this group for the duration of the
	# opening cinematic (see title_intro.gd _gate_gameplay_ux), so it isn't
	# visible over the pre-title lake shot.
	add_to_group(&"hud")
	_dress(_journal_button, _JOURNAL_ICON)
	_dress(_pause_button, _PAUSE_ICON)
	_journal_button.pressed.connect(func() -> void:
		if field_journal != null and field_journal.may_toggle():
			field_journal.toggle()
	)
	_pause_button.pressed.connect(func() -> void:
		if pause_menu != null:
			pause_menu.toggle()
	)


## Raise the journal icon by `px`, for the FTUE's bob; 0 puts it back. A hovered icon
## is the pointer's.
func bob_journal(px: int) -> void:
	if not _journal_button.is_hovered():
		(_journal_button.get_child(0) as Control).position.y = -px


## Frameless: the icon is the whole button. It is a child and not Button.icon so
## it can move under the cursor while the clickable rect stays where it is.
func _dress(button: Button, texture: Texture2D) -> void:
	var empty := StyleBoxEmpty.new()
	for state: StringName in [&"normal", &"hover", &"pressed", &"focus"]:
		button.add_theme_stylebox_override(state, empty)
	var icon := PixelUI.make_icon_fill(texture)
	button.add_child(icon)
	button.mouse_entered.connect(func() -> void: icon.position.y = -_HOVER_LIFT)
	button.mouse_exited.connect(func() -> void: icon.position.y = 0.0)
	button.button_down.connect(func() -> void: icon.position.y = 0.0)
	button.button_up.connect(func() -> void:
		icon.position.y = -_HOVER_LIFT if button.is_hovered() else 0.0
	)
