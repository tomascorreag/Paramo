extends SceneTree
## Renders the pause modal's four views in both locales.
##
## The modal is pixel-pinned: Panel.custom_minimum_size IS the content box (the
## MarginContainer is anchored to the panel rect, not sized by it), so a view
## that outgrows it is drawn OUTSIDE the frame with no error, and a translation
## that outgrows a row is clipped with no error. test_locale_manager.gd measures
## both; this is how you look at the result. Saved states:
##
##   0_main_en / 1_main_es      settings + info sections
##   2_about_en / 3_about_es    credits + the licence links, under the back arrow
##   4_confirm_en / 5_confirm_es the restart guard
##   6_lang_en / 7_lang_es      the language dropdown, open
##   8_check_en                 the fullscreen checkbox ticked
##   9_credits_en / 9_credits_es  the photographs seen and who took them, a page of about
##   10_foot_en / 10_foot_es    the same, turned by the mouse wheel to its foot
##   11_none_en / 11_none_es    the same before any has been seen
##
## What to look for, i.e. the failures it exists to catch:
##   - Every row's glyphs inside its frame, in BOTH languages. Spanish runs ~25%
##     longer and "licencias de terceros" is the longest label in the panel.
##   - The About view must not push content under the Resume button, which is
##     anchored to the panel's bottom edge rather than being part of the stack.
##   - The author line's á and the middot must render, not tofu. The panel uses
##     the theme face (Tiny5, full Spanish set) — Eggmode would drop both.
##   - The open dropdown must sit UNDER its row and over the rows below it, and
##     its frame must not run past the panel's own frame.
##   - The back chevron only appears on the submenu states (2..5, 9), never on main.
##
## Needs a rendering context — do NOT pass --headless.
##
##   $G \
##       --path . --script res://scripts/tools/preview_pause_menu.gd -- --out preview_out/pause
##
## Args:
##   --out <dir>    output directory (default: user://)

const PAUSE_PATH := "res://scenes/ui/pause_menu.tscn"

const VIEW_SIZE := Vector2i(480, 270)
const PIXEL_SCALE := 3
## The panel is 184x164 centred in the 480x270 view, i.e. x 148..332, y 53..217.
## This crop is the panel plus a margin for the Resume button's overhang.
const CROP := Rect2i(138, 43, 204, 184)
## Palette P30 #14233A — stands in for the world behind the dim layer.
const BG := Color8(0x14, 0x23, 0x3A, 0xFF)

## name -> [locale, PauseMenu.View ordinal, language dropdown open, checkbox on]
const STATES: Array[Array] = [
	["0_main_en", "en_GB", 0, false, false],
	["1_main_es", "es_CO", 0, false, false],
	["2_about_en", "en_GB", 2, false, false],
	["3_about_es", "es_CO", 2, false, false],
	["4_confirm_en", "en_GB", 1, false, false],
	["5_confirm_es", "es_CO", 1, false, false],
	["6_lang_en", "en_GB", 0, true, false],
	["7_lang_es", "es_CO", 0, true, false],
	["8_check_en", "en_GB", 0, false, true],
	["9_credits_en", "en_GB", 3, false, false],
	["9_credits_es", "es_CO", 3, false, false],
	["10_foot_en", "en_GB", 3, false, false],
	["10_foot_es", "es_CO", 3, false, false],
	["11_none_en", "en_GB", 3, false, false],
	["11_none_es", "es_CO", 3, false, false],
]

## Two frames of settle (the containers lay out on the frame after the view
## swap), then capture.
const FRAMES_PER_STATE: int = 4

var _out_dir: String = "user://"
var _vp: SubViewport
var _pause: CanvasLayer
var _codex: Node
var _frames: int = 0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("preview_pause_menu needs a rendering context. Drop --headless.")
		quit(1)
		return

	_out_dir = ToolArgs.out_dir(_out_dir)

	_vp = SubViewport.new()
	_vp.size = VIEW_SIZE
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_vp.disable_3d = true
	_vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	root.add_child(_vp)

	var bg_layer := CanvasLayer.new()
	bg_layer.layer = 0
	_vp.add_child(bg_layer)
	var bg := ColorRect.new()
	bg.size = Vector2(VIEW_SIZE)
	bg.color = BG
	bg_layer.add_child(bg)

	var packed := load(PAUSE_PATH) as PackedScene
	if packed == null:
		push_error("preview_pause_menu: could not load %s" % PAUSE_PATH)
		quit(1)
		return
	_pause = packed.instantiate() as CanvasLayer
	_vp.add_child(_pause)


func _process(_delta: float) -> bool:
	var t: int = _frames
	_frames += 1
	var index: int = t / FRAMES_PER_STATE
	if index >= STATES.size():
		quit(0)
		return true
	match t % FRAMES_PER_STATE:
		0:
			_build(STATES[index])
		FRAMES_PER_STATE - 2:
			if "_foot_" in String(STATES[index][0]):
				_wheel_to_the_foot()
		FRAMES_PER_STATE - 1:
			_capture(String(STATES[index][0]))
	return false


func _build(state: Array) -> void:
	# Shown by hand rather than through open(): open() pauses the tree, which
	# would stop this tool's own _process. It must happen HERE and not in
	# _initialize — the scene's _ready runs after that and sets visible = false.
	_pause.visible = true
	TranslationServer.set_locale(String(state[1]))
	# The language row's value is literal, not a key, so it does not follow
	# NOTIFICATION_TRANSLATION_CHANGED — the menu refreshes it off LocaleManager,
	# which this tool bypasses. Ask for it by hand.
	_pause.call(&"_refresh_language_row")
	# The view swap closes the dropdown, so open it after, not before.
	_see_photos(not "_none_" in String(state[0]))
	_pause.call(&"_set_view", int(state[2]))
	if bool(state[3]):
		_pause.call(&"_toggle_language_popup")
	# The tick follows the real window mode, and this tool runs windowed — so the
	# ON state is set by hand. It is the only way to look at the widget's other
	# half without launching the game fullscreen.
	(_pause.get_node("%CheckFill") as Control).visible = bool(state[4])


# A run that has shown every photograph the game has, or none.
func _see_photos(all: bool) -> void:
	if _codex == null:
		_codex = (load("res://scripts/systems/ecology/species_codex.gd") as GDScript).new()
		root.add_child(_codex)
	_codex._shown.clear()
	if not all:
		return
	var registry: GDScript = load("res://scripts/data/animal_registry.gd")
	for object: Resource in ObjectRegistry.ALL:
		if object is PlantObjectData:
			_codex.photo_shown(object.species.sheet)
			_codex.photo_shown(object.species.field)
	for animal: Resource in registry.ALL:
		for photo: PhotoData in animal.trap_photos:
			_codex.photo_shown(photo)


# The wheel turned over a link: a button must hand it on to the list.
func _wheel_to_the_foot() -> void:
	var scroll := _pause.get_node("%CreditList") as ScrollContainer
	var links := scroll.find_children("*", "LinkButton", true, false)
	for i in 200:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_WHEEL_DOWN
		e.pressed = true
		e.position = (links[0] as LinkButton).get_global_rect().get_center() if i == 0 \
				else scroll.get_global_rect().get_center()
		e.global_position = e.position
		_vp.push_input(e, true)
		if i == 0 and scroll.scroll_vertical == 0:
			push_error("preview_pause_menu: the wheel over a link does not scroll the credits.")
	var bar := scroll.get_v_scroll_bar()
	if scroll.scroll_vertical < bar.max_value - bar.page:
		push_error("preview_pause_menu: the wheel does not reach the end of the credits.")


func _capture(name_: String) -> void:
	var img := _vp.get_texture().get_image()
	img.save_png("%spause_%s_full.png" % [_out_dir, name_])
	var crop := img.get_region(CROP)
	crop.save_png("%spause_%s.png" % [_out_dir, name_])
	ToolShot.upscaled(crop, PIXEL_SCALE).save_png("%spause_%s_%dx.png" % [_out_dir, name_, PIXEL_SCALE])
	print("saved pause_%s" % name_)
