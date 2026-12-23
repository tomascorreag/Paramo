class_name FlashGlow
extends Node2D

## The light a camera flash throws on the ground and air around it: a camera
## trap's picture, or a plant being identified
## (Frailejon.play_photo_flash).
##
## Additive and UNSHADED: CanvasModulate is the night here, and a shaded glow
## would be dimmed exactly when it should be brightest.

const LEVELS: int = 6

static var _textures: Dictionary = {}  # Vector2i -> ImageTexture
static var _mat: CanvasItemMaterial

var color: Color = Palette.TEXT
## Full size in texels; 2:1-ish, like the ground it lies on.
var extent: Vector2i = Vector2i(112, 64)


func _init() -> void:
	if _mat == null:
		_mat = CanvasItemMaterial.new()
		_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		_mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = _mat
	# Over its neighbours: light falls on the tussock in front too.
	z_index = 1
	visible = false


## Full brightness now (`strength` of it), gone after `seconds`. The tween is
## returned so a one-off can free the glow when it ends.
func fire(seconds: float, strength: float = 1.0) -> Tween:
	visible = true
	modulate.a = strength
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, seconds).set_ease(Tween.EASE_OUT) \
			.set_trans(Tween.TRANS_CUBIC)
	tw.tween_callback(func() -> void: visible = false)
	return tw


func _draw() -> void:
	draw_texture(_texture(extent), -Vector2(extent) * 0.5, color)


# White with the falloff in alpha, banded and dithered on the art's own texels.
# draw_circle would rasterise at window resolution and put a smooth edge among
# the pixels.
static func _texture(size: Vector2i) -> ImageTexture:
	if _textures.has(size):
		return _textures[size]
	const BAYER: Array[int] = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
	var img := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	var half := Vector2(size) * 0.5
	for y in size.y:
		for x in size.x:
			var p := (Vector2(x + 0.5, y + 0.5) - half) / half
			var light: float = pow(maxf(0.0, 1.0 - p.length()), 1.3)
			var dither: float = (BAYER[(y % 4) * 4 + x % 4] + 0.5) / 16.0
			var a: float = floorf(light * LEVELS + dither) / LEVELS
			img.set_pixel(x, y, Color(Color.WHITE, clampf(a, 0.0, 1.0)))
	_textures[size] = ImageTexture.create_from_image(img)
	return _textures[size]
