class_name CellOutline
extends Node2D

## A line on the ground, fading out on both sides: around a set of cells along the edges
## of their tiles (show_cells), or a ring on one (show_ring). Round cells it follows the
## ground: ramps tilt it, and a terrace step gets an upright.
## Drawn once into a texture of art pixels, so however long the line it is one canvas item.

const _FADE_IN: float = 0.15
## Opacity of the whole thing; _FALLOFF is only its shape.
const _STRENGTH: float = 0.6
## Opacity by distance from the line, in art pixels, before _STRENGTH.
const _FALLOFF: Array[float] = [1.0, 0.5, 0.32, 0.18, 0.08]
## Each side of a cell: the neighbour across it, and its two corners as signs along the
## grid's axes.
const _SIDES: Array[Array] = [
	[Vector2i(1, 0), Vector2i(1, -1), Vector2i(1, 1)],
	[Vector2i(0, 1), Vector2i(1, 1), Vector2i(-1, 1)],
	[Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(-1, -1)],
	[Vector2i(0, -1), Vector2i(-1, -1), Vector2i(1, -1)],
]
const _NEXT_TO: Array[Vector2i] = [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]
## Half the ring's width and height: a circle lying on a tile, touching its four sides.
const _RING_HALF := Vector2i(16, 8)

## The line's colour and the opacity of the whole thing. Set before showing it.
var color: Color = Palette.TEXT
var strength: float = _STRENGTH

var _texture: ImageTexture
var _origin: Vector2


func _init() -> void:
	# CanvasModulate is the night tint and would hide the line in the dark.
	var mat := CanvasItemMaterial.new()
	mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = mat


func show_cells(cells: Array[Vector2i], pathfinder: Pathfinder) -> void:
	_show(border_pixels(cells, pathfinder))


## Flat on a ramp too, like the reticle's circle.
func show_ring(cell: Vector2i, pathfinder: Pathfinder) -> void:
	_show(ring_pixels(Vector2i(pathfinder.cell_visual_center(cell).round())))


func _show(line: Dictionary[Vector2i, bool]) -> void:
	clear()
	if line.is_empty():
		return
	# The pixels are in world space, and the overlay this hangs from is not at its origin.
	global_position = Vector2.ZERO
	_bake(line)
	visible = true
	queue_redraw()
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", strength, _FADE_IN)


func clear() -> void:
	_texture = null
	visible = false


func _draw() -> void:
	if _texture != null:
		draw_texture(_texture, _origin)


## The world pixels of the line around `cells`, as a set.
static func border_pixels(cells: Array[Vector2i], pathfinder: Pathfinder) -> Dictionary[Vector2i, bool]:
	var inside: Dictionary[Vector2i, bool] = {}
	for c: Vector2i in cells:
		inside[c] = true
	var out: Dictionary[Vector2i, bool] = {}
	# Where the line meets each grid corner. Two heights there is a terrace step.
	var joints: Dictionary[Vector2i, Vector2i] = {}
	for c: Vector2i in cells:
		var tile := pathfinder.get_tile(c)
		if tile == null:
			continue
		var base := Vector2i(pathfinder.cell_to_world(c).round())
		for side: Array in _SIDES:
			var across: Vector2i = side[0]
			if inside.has(c + across):
				continue
			var ends: Array[Vector2i] = []
			for corner: Vector2i in [side[1], side[2]]:
				var at := base + Vector2i((corner.x - corner.y) * 8,
						(corner.x + corner.y) * 4 - _corner_height(tile, corner))
				ends.append(at)
				var joint: Vector2i = c * 2 + corner
				if joints.has(joint):
					_upright(out, at.x, at.y, joints[joint].y)
				joints[joint] = at
			_edge(out, ends[0], ends[1])
	return out


## The world pixels of a ring round `centre`, as a set.
static func ring_pixels(centre: Vector2i) -> Dictionary[Vector2i, bool]:
	var out: Dictionary[Vector2i, bool] = {}
	for y: int in range(-_RING_HALF.y, _RING_HALF.y):
		for x: int in range(-_RING_HALF.x, _RING_HALF.x):
			var at := Vector2i(x, y)
			if _in_ring(at) and _NEXT_TO.any(func(step: Vector2i) -> bool: return not _in_ring(at + step)):
				out[centre + at] = true
	return out


static func _in_ring(at: Vector2i) -> bool:
	return ((Vector2(at) + Vector2(0.5, 0.5)) / Vector2(_RING_HALF)).length_squared() <= 1.0


static func _edge(out: Dictionary[Vector2i, bool], a: Vector2i, b: Vector2i) -> void:
	if a.x > b.x:
		var swap := a
		a = b
		b = swap
	var last: int = a.y
	for x: int in range(a.x, b.x):
		var y: int = floori(lerpf(a.y, b.y, (x - a.x + 0.5) / (b.x - a.x)))
		# A ramp's side can be steeper than one pixel per column.
		if absi(y - last) > 1:
			_upright(out, x, y, last)
		out[Vector2i(x, y)] = true
		last = y


static func _upright(out: Dictionary[Vector2i, bool], x: int, from_y: int, to_y: int) -> void:
	for y: int in range(mini(from_y, to_y), maxi(from_y, to_y)):
		out[Vector2i(x, y)] = true


static func _corner_height(tile: CellData, corner: Vector2i) -> int:
	var up: int = corner.x * tile.rise_dir.x + corner.y * tile.rise_dir.y
	var steps: float = tile.altitude_center
	if up > 0:
		steps = tile.altitude_high
	elif up < 0:
		steps = tile.altitude_low
	return roundi(steps * Pathfinder.HALF_STEP_PX)


# Grow the line outwards a pixel at a time, fainter each time.
func _bake(line: Dictionary[Vector2i, bool]) -> void:
	var first: Vector2i = line.keys()[0]
	var bounds := Rect2i(first, Vector2i.ONE)
	for p: Vector2i in line:
		bounds = bounds.merge(Rect2i(p, Vector2i.ONE))
	bounds = bounds.grow(_FALLOFF.size() - 1)
	var image := Image.create_empty(bounds.size.x, bounds.size.y, false, Image.FORMAT_RGBA8)
	var seen: Dictionary[Vector2i, bool] = line.duplicate()
	var ring: Array[Vector2i] = line.keys()
	for alpha: float in _FALLOFF:
		var faded := Palette.with_alpha(color, alpha)
		var next: Array[Vector2i] = []
		for p: Vector2i in ring:
			image.set_pixelv(p - bounds.position, faded)
			for step: Vector2i in _NEXT_TO:
				if not seen.has(p + step):
					seen[p + step] = true
					next.append(p + step)
		ring = next
	_origin = Vector2(bounds.position)
	_texture = ImageTexture.create_from_image(image)
