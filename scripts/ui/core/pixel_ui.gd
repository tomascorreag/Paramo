class_name PixelUI
extends RefCounted

## Shared procedural UI primitives that snap to the fake-low-res pixel grid.
##
## The project fakes a low resolution by upscaling the whole 480x270 canvas by an
## integer factor (see DisplayManager), so anything authored on integer texels
## stays crisp. These helpers keep the "build UI in code" paths (HUD, radial menu,
## loading overlay) consistent instead of each re-deriving the same setup.
##
## No grid-snap helper is provided on purpose: every fractional position in the
## project today is a deliberate animation (menu burst, radial fan-out, icon
## follow) where snapping would cause visible stair-stepping. Add one only when a
## static procedural placement actually needs it.


## Icon that fills its parent Control (corner button, radial center).
## Nearest filter keeps pixels crisp; ignores mouse so it doesn't eat clicks.
static func make_icon_fill(tex: Texture2D) -> TextureRect:
	var r := TextureRect.new()
	r.texture = tex
	r.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return r


## Icon sized to its texture; the caller positions it (radial menu item).
static func make_icon_sized(tex: Texture2D) -> TextureRect:
	var r := TextureRect.new()
	r.texture = tex
	r.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.custom_minimum_size = tex.get_size()
	r.size = tex.get_size()
	return r


# --- PNG-sprite nine-patch frames -------------------------------------------
#
# The UX atlas (icons.png) carries hand-drawn rounded-rect corner sprites in its
# second row. Godot 9-slices them at runtime by region and margin, so the sheet
# needs no pre-cutting (the equivalent of Unity's sprite border). The sprites are
# WHITE masks, so self_modulate tints them to any palette color.
#
# Tight bounding boxes + corner insets read from the sprite pixels:
#   solid  — filled rounded rect,     8x8 at (4,20); 2px corner   -> buttons / fills

const _ATLAS_PATH := "res://assets/sprites/UX/icons.png"
const SOLID_REGION := Rect2(20, 20, 8, 8)    # row 2, col 2 (filled) — col 2 starts at x=16
const SOLID_MARGIN := 2

static var _atlas_tex: Texture2D


static func _atlas() -> Texture2D:
	if _atlas_tex == null:
		_atlas_tex = load(_ATLAS_PATH)
	return _atlas_tex


## Standalone stretchable FILLED rounded rect (the solid sprite). Caller sizes
## and positions it — e.g. the tutorial's skip-button sweep, or a fill behind a
## frame where a stylebox isn't convenient. Nearest filter, ignores mouse.
static func make_solid_ninepatch(tint: Color) -> NinePatchRect:
	return _ninepatch(SOLID_REGION, SOLID_MARGIN, tint)


static func _ninepatch(region: Rect2, margin: int, tint: Color) -> NinePatchRect:
	var np := NinePatchRect.new()
	np.texture = _atlas()
	np.region_rect = region
	np.patch_margin_left = margin
	np.patch_margin_top = margin
	np.patch_margin_right = margin
	np.patch_margin_bottom = margin
	np.self_modulate = tint
	np.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	np.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return np
