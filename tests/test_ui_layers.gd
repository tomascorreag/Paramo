extends GutTest

# Guards the UI foundation (scripts/ui/core): the layer registry, the Palette
# single-source-of-truth, and the shared PixelUI primitives.
#
# The most important check is layer-drift: .tscn files can't reference the
# UILayers constants, so a scene's authored `layer` can silently diverge from the
# registry. These tests instantiate the scenes WITHOUT adding them to the tree
# (so _ready never runs) and compare the authored value to the constant.

const HUD_SCENE: PackedScene = preload("res://scenes/ui/hud.tscn")
const DEBUG_SCENE: PackedScene = preload("res://scenes/ui/debug_overlay.tscn")
const TITLE_SCENE: PackedScene = preload("res://scenes/ui/title_intro.tscn")
const PAUSE_SCENE: PackedScene = preload("res://scenes/ui/pause_menu.tscn")
const JOURNAL_SCENE: PackedScene = preload("res://scenes/ui/field_journal.tscn")


# --- Layer registry ------------------------------------------------------------

func test_authored_scene_layers_match_registry() -> void:
	var hud: CanvasLayer = autofree(HUD_SCENE.instantiate())
	assert_eq(hud.layer, UILayers.HUD, "hud.tscn layer must match UILayers.HUD")

	var dbg: CanvasLayer = autofree(DEBUG_SCENE.instantiate())
	assert_eq(dbg.layer, UILayers.DEBUG, "debug_overlay.tscn layer must match UILayers.DEBUG")

	var title: CanvasLayer = autofree(TITLE_SCENE.instantiate())
	assert_eq(title.layer, UILayers.TITLE, "title_intro.tscn layer must match UILayers.TITLE")

	var pause: CanvasLayer = autofree(PAUSE_SCENE.instantiate())
	assert_eq(pause.layer, UILayers.PAUSE, "pause_menu.tscn layer must match UILayers.PAUSE")

	var journal: CanvasLayer = autofree(JOURNAL_SCENE.instantiate())
	assert_eq(journal.layer, UILayers.JOURNAL, "field_journal.tscn layer must match UILayers.JOURNAL")


func test_no_two_layers_collide() -> void:
	var layers: Array[int] = [
		UILayers.POST_PROCESS,
		UILayers.FIRE_AURA,
		UILayers.HUD,
		UILayers.TOAST,
		UILayers.RADIAL_MENU,
		UILayers.JOURNAL,
		UILayers.CAMERA_TRAP,
		UILayers.TUTORIAL,
		UILayers.PAUSE,
		UILayers.LOADING,
		UILayers.TITLE,
		UILayers.DEBUG,
	]
	var seen: Dictionary = {}
	for l in layers:
		assert_false(seen.has(l), "duplicate UILayers value: %d" % l)
		seen[l] = true


# --- Palette -------------------------------------------------------------------

func test_palette_has_33_entries() -> void:
	assert_eq(Palette.COLORS.size(), 33)


func test_palette_index_32_duplicates_00() -> void:
	assert_eq(Palette.at(32), Palette.at(0))


func test_palette_at_clamps_out_of_range() -> void:
	assert_eq(Palette.at(-5), Palette.at(0))
	assert_eq(Palette.at(999), Palette.at(32))


func test_palette_with_alpha_keeps_rgb() -> void:
	var c := Palette.with_alpha(Palette.PANEL_BG, 0.5)
	assert_eq(c.r, Palette.PANEL_BG.r)
	assert_eq(c.g, Palette.PANEL_BG.g)
	assert_eq(c.b, Palette.PANEL_BG.b)
	assert_almost_eq(c.a, 0.5, 0.0001)


# --- Corner buttons ------------------------------------------------------------

# make_icon_fill scales its texture to the button, so a rect that isn't the
# icon's own size resamples the pixel art without an error.
func test_corner_icons_are_drawn_texel_for_texel() -> void:
	var hud: CanvasLayer = add_child_autofree(HUD_SCENE.instantiate())
	for path: NodePath in [^"JournalButton", ^"PauseButton"]:
		var button: Button = hud.get_node(path)
		var icon: TextureRect = button.get_child(0)
		assert_eq(button.size, icon.texture.get_size(), "%s must be its icon's size" % path)


func test_corner_buttons_sit_in_their_corners() -> void:
	# Its own viewport: headless, the window is 64 px. 288x162 is 1440x810 windowed
	# on a 1440p monitor, the narrowest view in normal use.
	var view := SubViewport.new()
	view.size = Vector2i(288, 162)
	add_child_autofree(view)
	var hud: Node = HUD_SCENE.instantiate()
	view.add_child(hud)
	var journal: Rect2 = (hud.get_node(^"JournalButton") as Button).get_global_rect()
	var pause: Rect2 = (hud.get_node(^"PauseButton") as Button).get_global_rect()
	# Left of the centred tutorial strip, which draws over the HUD.
	var free_w: float = (288.0 - TutorialStrip._STRIP_WIDTH) / 2.0
	var top := Rect2(0.0, 0.0, free_w, 81.0)
	var bottom := Rect2(0.0, 81.0, free_w, 81.0)
	assert_true(top.encloses(pause), "pause button %s outside %s" % [pause, top])
	assert_true(bottom.encloses(journal), "journal button %s outside %s" % [journal, bottom])


# --- PixelUI -------------------------------------------------------------------


func test_make_icon_fill_is_nearest() -> void:
	var tex := PlaceholderTexture2D.new()
	var r: TextureRect = autofree(PixelUI.make_icon_fill(tex))
	assert_eq(r.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)
	assert_eq(r.mouse_filter, Control.MOUSE_FILTER_IGNORE)


func test_make_icon_sized_matches_texture_size() -> void:
	var tex := PlaceholderTexture2D.new()
	tex.size = Vector2(16, 16)
	var r: TextureRect = autofree(PixelUI.make_icon_sized(tex))
	assert_eq(r.size, Vector2(16, 16))
	assert_eq(r.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)
