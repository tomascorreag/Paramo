class_name DiscoveryBurst
extends Node2D

## What goes off around a plant the first time it is identified, on top of the
## plant's own gold flash (SpawnFlash.discovered_tween): a gold glow, a ring
## running out over the ground, and sparks thrown up off the plant.
##
## One node per discovery, freed by its own tween, so it freezes with the world
## under a pause. A run has a handful of discoveries; nothing is pooled.
##
## Everything is drawn on whole texels and in palette colours at full alpha:
## the ring and the sparks thin out instead of fading.

const DURATION: float = 0.95
const GLOW_TIME: float = 0.75
## Below 1 so the plant stays readable as a gold silhouette inside the light.
const GLOW_STRENGTH: float = 0.75

const RING_TIME: float = 0.5
const RING_RADIUS: float = 44.0
const SPARKS: int = 14

static var _mat: CanvasItemMaterial

## The ring's centre, where the plant meets the ground. The node itself sits at
## the middle of the plant's 32 px frame, where the light comes from, and every
## plant's frame is drawn 8 px above its cell (scenes/tools/frailejon.tscn).
const GROUND := Vector2(0.0, 8.0)

var _t: float = 0.0:
	set(value):
		_t = value
		queue_redraw()
# Each {dir: Vector2, reach, life, size, color}.
var _sparks: Array[Dictionary] = []


## Set one off on `host` at `at` (local), the middle of the plant's art.
static func spawn(host: Node2D, at: Vector2) -> DiscoveryBurst:
	var b := DiscoveryBurst.new()
	b.position = at.round()
	host.add_child(b)
	return b


func _ready() -> void:
	if _mat == null:
		_mat = CanvasItemMaterial.new()
		_mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = _mat
	z_index = 2
	for i in SPARKS:
		# A fan over the upper half, evenly dealt with a little jitter: free
		# random angles clump, and a clump reads as a stray pixel blob.
		var angle: float = lerpf(-PI * 1.08, PI * 0.08, (i + randf()) / SPARKS)
		_sparks.append({
			"dir": Vector2(cos(angle), sin(angle)),
			"reach": randf_range(10.0, 36.0),
			"life": randf_range(0.5, DURATION),
			"size": 2 if i % 3 != 0 else 1,
			"color": [Palette.ACCENT, Palette.TEXT, Palette.ACCENT, Palette.ACCENT_SOFT][i % 4],
		})
	var glow := FlashGlow.new()
	glow.color = SpawnFlash.DISCOVER_COLOR
	glow.extent = Vector2i(100, 64)
	add_child(glow)
	glow.fire(GLOW_TIME, GLOW_STRENGTH)
	var tw := create_tween()
	tw.tween_property(self, "_t", DURATION, DURATION)
	tw.tween_callback(queue_free)


func _draw() -> void:
	_draw_ring()
	for s: Dictionary in _sparks:
		var k: float = _t / float(s["life"])
		if k >= 1.0:
			continue
		# Thrown out fast, then hanging: ease-out on the way, a slight fall.
		var out: float = 1.0 - pow(1.0 - k, 3.0)
		var at: Vector2 = (s["dir"] as Vector2) * (6.0 + float(s["reach"]) * out)
		at.y += 7.0 * k * k
		# Shrinks to one texel, then blinks out.
		var size: int = int(s["size"]) if k < 0.55 else 1
		if k > 0.75 and int(_t * 24.0) % 2 == 0:
			continue
		draw_rect(Rect2(at.round(), Vector2(size, size)), s["color"])


# A 2:1 ellipse on the ground plane, one texel thick, losing every other texel
# and then three of four as it runs out.
func _draw_ring() -> void:
	var k: float = _t / RING_TIME
	if k >= 1.0:
		return
	var r: float = lerpf(8.0, RING_RADIUS, 1.0 - pow(1.0 - k, 2.0))
	var keep_every: int = 1 if k < 0.35 else (2 if k < 0.7 else 4)
	var steps: int = int(TAU * r)
	var last := Vector2.INF
	for i in steps:
		if i % keep_every != 0:
			continue
		var a: float = TAU * i / steps
		var at := (GROUND + Vector2(cos(a) * r, sin(a) * r * 0.5)).round()
		if at != last:
			draw_rect(Rect2(at, Vector2.ONE), SpawnFlash.DISCOVER_COLOR)
		last = at
