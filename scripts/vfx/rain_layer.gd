class_name RainLayer
extends CanvasLayer
## RainLayer — exposes `set_amount()` for the debug overlay and each frame
## pushes (a) the active camera's world top-left, so the rain pattern stays
## anchored to the world, and (b) the DayNight ambient tint (the same
## CanvasModulate that tints the world itself), so the rain reads as part of
## the scene's lighting at every time of day.

const GROUP: StringName = &"rain_layer"
const AMBIENT_GROUP: StringName = &"ambient_modulate"
const LANTERN_GROUP: StringName = &"player_lantern"

const PARAM_AMOUNT: StringName = &"rain_amount"
const PARAM_STREAK_ANGLE: StringName = &"streak_angle"
const PARAM_CAMERA: StringName = &"camera_offset"
const PARAM_VIEWPORT: StringName = &"viewport_size"
const PARAM_TINT: StringName = &"tint_color"
const PARAM_LANTERN_POS: StringName = &"lantern_pos_view"
const PARAM_LANTERN_RADIUS: StringName = &"lantern_radius_px"
const PARAM_LANTERN_ENERGY: StringName = &"lantern_energy"
const PARAM_LANTERN_COLOR: StringName = &"lantern_color"

## Frames the dry rain pass is drawn at load, see _warm_up. The buffer only renders
## once its quad has been on screen for a frame, and the desktop driver was measured
## stalling a second time on about the seventh draw.
const WARM_FRAMES: int = 12
## Engine metadata that turns the warm-up off, so profile_rain_onset.gd can price it.
const SKIP_WARM_UP: StringName = &"skip_rain_shader_warmup"

const LANTERN_FAR_OFFSCREEN := Vector2(-100000.0, -100000.0)

@onready var _rect: ColorRect = $RainRect
var _buffer: SubViewport
var _quad: Sprite2D
var _mat: ShaderMaterial
var _vp_size: Vector2 = Vector2(480, 270)
var _ambient: CanvasModulate
var _lantern: PlayerLightController
var _lantern_lookup_done: bool = false
var _warming: bool = false


func _ready() -> void:
	add_to_group(GROUP)
	_mat = _rect.material as ShaderMaterial
	_build_buffer()
	# The shader's world_px math spans the LOGICAL viewport (window/N, see
	# DisplayManager), which is almost never the authored 480x270 — track the
	# real rect and follow resizes, or the pattern desyncs from the camera.
	get_viewport().size_changed.connect(_update_viewport_size)
	_update_viewport_size()
	# Start dry regardless of the authored scene value. Nothing else zeroes the
	# rain at load, and the only driver (DayNightSceneController._process) is
	# suppressed while TimeManager is paused — so without this the title gate's
	# paused window would render the scene's default rain_amount over the lake.
	set_amount(0.0)
	if not Engine.has_meta(SKIP_WARM_UP):
		_warm_up()
	# The CanvasModulate that tints the World canvas. Same tint applied to the
	# world — using the BG rect instead darkens rain (BG is HSV-halved to avoid
	# double-tinting). If absent (e.g. rain instanced outside a gameplay map)
	# the tint stays at its inspector default.
	_ambient = get_tree().get_first_node_in_group(AMBIENT_GROUP) as CanvasModulate
	# Lantern lookup deferred so Player._ready (which mounts the controller and
	# adds it to LANTERN_GROUP) has run first.
	call_deferred(&"_resolve_lantern")


# A canvas shader is compiled on its first draw, on the main thread, and a hidden
# rect is never drawn: the bill used to arrive with the first drop of the run. So
# the pass is shown while the map loads. At amount 0 every drop is discarded and
# the output is transparent, so nothing appears even over the title's lake. It is
# the real rect, buffer and quad, so nothing is left for the first storm to build.
func _warm_up() -> void:
	var tree := get_tree()
	_warming = true
	set_amount(get_amount())
	for _i in WARM_FRAMES:
		await tree.process_frame
	_warming = false
	set_amount(get_amount())


# Rain is drawn at LOGICAL resolution and upscaled. The shader snaps to logical
# pixels but would run once per DEVICE pixel on the window's canvas, repeating
# identical work N x N times (16x at scale 4): 55-70% of the web frame on an
# Intel iGPU. See dev-notes/performance.md, "Rain, measured wet".
#
# UPDATE_WHEN_VISIBLE, not ALWAYS: the buffer then costs nothing whenever the
# quad is not drawn, whether set_amount hid it or a tool hid the whole layer.
#
# The quad is a Sprite2D because a Control's position snaps to whole pixels,
# which would throw away the sub-pixel shift _process gives it.
func _build_buffer() -> void:
	_buffer = SubViewport.new()
	_buffer.transparent_bg = true
	_buffer.disable_3d = true
	_buffer.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	add_child(_buffer)
	_rect.reparent(_buffer, false)
	_quad = Sprite2D.new()
	_quad.centered = false
	_quad.texture = _buffer.get_texture()
	_quad.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var blend := CanvasItemMaterial.new()
	blend.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
	_quad.material = blend
	add_child(_quad)


func _update_viewport_size() -> void:
	_vp_size = get_viewport().get_visible_rect().size
	# One spare pixel each way: the quad is shifted up-left by the camera's
	# fraction of a pixel, and would otherwise bare the far edges.
	var px := Vector2i(_vp_size.ceil()) + Vector2i.ONE
	_buffer.size = px
	if _mat != null:
		_mat.set_shader_parameter(PARAM_VIEWPORT, Vector2(px))


func _resolve_lantern() -> void:
	_lantern = get_tree().get_first_node_in_group(LANTERN_GROUP) as PlayerLightController
	_lantern_lookup_done = true


func _process(_delta: float) -> void:
	# Skip the per-frame uniform pushes while the rain pass is hidden (set_amount
	# toggles _rect.visible); nothing is drawn, so there is nothing to update.
	if _mat == null or _rect == null or not _rect.visible:
		return

	var cam_off: Vector2 = Vector2.ZERO
	var cam: Camera2D = get_viewport().get_camera_2d()
	if cam != null:
		var center: Vector2 = cam.get_screen_center_position()
		var exact: Vector2 = center - _vp_size * 0.5
		# The buffer holds whole world pixels; the fraction goes on the quad.
		cam_off = exact.floor()
		_quad.position = cam_off - exact
		_mat.set_shader_parameter(PARAM_CAMERA, cam_off)

	if _ambient != null:
		_mat.set_shader_parameter(PARAM_TINT, _ambient.color)

	_update_lantern(cam_off)


# Pushes the active lantern's view-space position, elliptical radius, energy,
# and color to the shader. Lookup happens once after _ready (deferred); maps
# without a player just leave lantern_energy at 0 and rain renders unchanged.
func _update_lantern(cam_off: Vector2) -> void:
	if not _lantern_lookup_done:
		return
	if _lantern == null or not is_instance_valid(_lantern) or not _lantern.enabled:
		_mat.set_shader_parameter(PARAM_LANTERN_ENERGY, 0.0)
		_mat.set_shader_parameter(PARAM_LANTERN_POS, LANTERN_FAR_OFFSCREEN)
		return

	var r: float = _lantern.get_effective_radius_px()
	var gscale: Vector2 = _lantern.global_scale
	var radius_px := Vector2(r * absf(gscale.x), r * absf(gscale.y))
	var norm_energy: float = _lantern.get_current_energy() / maxf(0.0001, _lantern.max_energy)

	_mat.set_shader_parameter(PARAM_LANTERN_POS, _lantern.global_position - cam_off)
	_mat.set_shader_parameter(PARAM_LANTERN_RADIUS, radius_px)
	_mat.set_shader_parameter(PARAM_LANTERN_ENERGY, clampf(norm_energy, 0.0, 1.0))
	_mat.set_shader_parameter(PARAM_LANTERN_COLOR, _lantern.color)


func set_amount(amount: float) -> void:
	var a: float = clamp(amount, 0.0, 1.0)
	# Hide the full-screen rain pass entirely when it isn't raining. A hidden
	# CanvasItem skips both its draw and its screen-filling fragment shader (the
	# loop nest costs tens of sin() per pixel even at amount 0), reclaiming GPU
	# during the idle majority of play. The epsilon re-shows it the instant a
	# storm ramps up (RAMPING_UP writes amount > 0 the same frame).
	if _rect != null:
		var wet: bool = a > 0.001 or _warming
		_rect.visible = wet
		_quad.visible = wet
	if _mat == null:
		return
	_mat.set_shader_parameter(PARAM_AMOUNT, a)


func get_amount() -> float:
	if _mat == null:
		return 0.0
	return float(_mat.get_shader_parameter(PARAM_AMOUNT))


## Driven by DayNightSceneController as
## angle = profile.rain_max_angle * rain_current * wind_current. Clamped to the
## shader's hint_range so values outside [-0.6, 0.6] don't make streaks miss
## the SPLASH_X_RADIUS neighborhood.
func set_streak_angle(angle: float) -> void:
	if _mat == null:
		return
	_mat.set_shader_parameter(PARAM_STREAK_ANGLE, clamp(angle, -0.6, 0.6))
