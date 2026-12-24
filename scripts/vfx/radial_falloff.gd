class_name RadialFalloff
extends RefCounted

## Light textures: a white disc whose alpha follows a curve from the centre (x = 0)
## to the rim (x = 1).

const _SIZE_PX: int = 128
const _STEPS: int = 32


static func bake(falloff: Curve) -> GradientTexture2D:
	var offsets := PackedFloat32Array()
	var colors := PackedColorArray()
	for i: int in range(_STEPS + 1):
		var d: float = float(i) / float(_STEPS)
		offsets.append(d)
		colors.append(Color(1.0, 1.0, 1.0, falloff.sample(d)))
	var ramp := Gradient.new()
	ramp.offsets = offsets
	ramp.colors = colors

	var tex := GradientTexture2D.new()
	tex.width = _SIZE_PX
	tex.height = _SIZE_PX
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.gradient = ramp
	return tex
