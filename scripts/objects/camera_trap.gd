class_name CameraTrap
extends WorldOccupant

# ============================================================================
# CameraTrap
# ============================================================================
#
# A camera on a tripod. When an animal that is out walks within RANGE cells of
# it, it takes a picture: a white flash around the camera, and a capture on its
# card that the player reads in CameraTrapViewer (ActionViewCameraTrap).
#
# One picture per VISIT: the animal has to leave the range before it can trigger
# the camera again, and the camera rests COOLDOWN seconds between pictures, so a
# rabbit grazing at its feet does not fill the card. The camera sees in every
# direction; the way the art faces is cosmetic.
#
# The card lives on this node: removing the camera discards its pictures.
#
# Rendering follows rock.gd (altitude lift on the sprite offset, the shadow
# reparented for its own y-sort). Unlike a rock it does NOT block its cell: a
# one-cell tripod that could wall the player in would need the traversal
# validators, for nothing.
#
# ============================================================================

const KIND: StringName = &"camera_trap"
const GROUP: StringName = &"camera_trap"

## Trigger distance in cells (Chebyshev).
const RANGE: int = 3
## Ground further than this above or below (half-steps) is out of shot.
const ALTITUDE_RANGE: float = 4.0
## Seconds between pictures; also the gap before a second animal is caught.
const COOLDOWN: float = 15.0
## Seconds between looks at the animals.
const POLL: float = 0.25
## Pictures on the card; the oldest goes first. Twelve is one row of thumbnails.
const CARD_SIZE: int = 12

const _WALK_PENALTY: float = 2.0
const _FLASH_TIME: float = 0.7
## Lens height over the cell centre, where the flash comes from.
const _LENS_PX: float = -10.0

const _TEX_LEFT: Texture2D = preload("res://resources/objects/variants/camera_trap_left.tres")
const _TEX_RIGHT: Texture2D = preload("res://resources/objects/variants/camera_trap_right.tres")

## Something on the card changed: a new picture, or one was looked at.
signal card_changed

## Lens toward screen right. Set before add_child.
var faces_right: bool = false

## Oldest first. Each is {species: AnimalSpeciesData, photo: TrapPhotoData,
## day: int (1-based), time: float (0..1), seen: bool}.
var captures: Array[Dictionary] = []

@onready var _sprite: Sprite2D = $Sprite2D
@onready var _shadow: Sprite2D = $Shadow

var _glow: FlashGlow
var _marker: TrapMarker
var _lift: float = 0.0
var _poll_left: float = 0.0
var _cooldown_left: float = 0.0
# Instance ids of the animals already photographed on their current visit.
var _inside: Dictionary = {}
var _taken: int = 0
var _pathfinder: Pathfinder
var _fauna: Node
var _flash_tween: Tween


func _ready() -> void:
	add_to_group(GROUP)
	var tex: Texture2D = _TEX_RIGHT if faces_right else _TEX_LEFT
	_sprite.texture = tex
	_shadow.texture = tex
	_pathfinder = get_tree().get_first_node_in_group(Pathfinder.GROUP_NAME) as Pathfinder
	if _pathfinder != null:
		_lift = -_pathfinder.altitude_center(cell) * Pathfinder.HALF_STEP_PX
	_sprite.offset.y += _lift

	_glow = FlashGlow.new()
	_glow.position.y = _lift + _LENS_PX
	add_child(_glow)
	_marker = TrapMarker.new()
	# Just clear of the top of the art (ink starts 5 px above the frame centre).
	_marker.position.y = _sprite.offset.y - 7.0
	add_child(_marker)
	_refresh_marker()

	_setup_shadow()
	_claim_cell()
	if _pathfinder != null:
		_pathfinder.graph_changed.connect(_claim_cell)


func _exit_tree() -> void:
	if is_instance_valid(_shadow):
		_shadow.queue_free()
	if is_instance_valid(_pathfinder) and _pathfinder.grid() != null:
		_pathfinder.grid().clear_occupant(cell, self)


# A rebuild makes a fresh grid, so the claim is renewed on every graph change.
func _claim_cell() -> void:
	if not is_inside_tree() or is_queued_for_deletion() or _pathfinder == null:
		return
	var grid := _pathfinder.grid()
	if grid != null and grid.occupant_at(cell) != self:
		grid.set_occupant(cell, self)


# --- Watching ---------------------------------------------------------------

func _process(delta: float) -> void:
	tick(delta)


func tick(delta: float) -> void:
	_cooldown_left = maxf(0.0, _cooldown_left - delta)
	_poll_left -= delta
	if _poll_left > 0.0:
		return
	_poll_left = POLL
	if _fauna == null or not is_instance_valid(_fauna):
		_fauna = get_tree().get_first_node_in_group(&"fauna_spawner")
		if _fauna == null:
			return
	watch(_fauna.call(&"live") as Array)


## One look at `animals`: forget the ones that left, photograph at most one that
## arrived. An animal that arrives while the camera rests stays un-photographed
## rather than being marked, so it is caught if it is still there afterwards.
func watch(animals: Array) -> void:
	var here: Dictionary = {}
	for a: Animal in animals:
		if not sees(a):
			continue
		var key: int = a.get_instance_id()
		if _inside.has(key):
			here[key] = true
		elif _cooldown_left <= 0.0 and take_picture(a.species):
			here[key] = true
	_inside = here


func sees(a: Animal) -> bool:
	if a == null or not is_instance_valid(a) or not a.is_out():
		return false
	var d: Vector2i = a.current_cell - cell
	if maxi(absi(d.x), absi(d.y)) > RANGE:
		return false
	if _pathfinder == null:
		return true
	return absf(_pathfinder.altitude_center(a.current_cell)
			- _pathfinder.altitude_center(cell)) <= ALTITUDE_RANGE


## Photograph `species`. False (and nothing happens) when it has no photographs:
## a flash with no picture behind it would read as a lost one.
func take_picture(species: AnimalSpeciesData) -> bool:
	if species == null or species.trap_photos.is_empty():
		return false
	captures.append({
		# Round the species' photographs in order, so none repeats before all
		# of them have been seen.
		"species": species,
		"photo": species.trap_photos[_taken % species.trap_photos.size()],
		"day": TimeManager.day_count + 1,
		"time": TimeManager.time_of_day,
		"seen": false,
	})
	_taken += 1
	if captures.size() > CARD_SIZE:
		captures.pop_front()
	_cooldown_left = COOLDOWN
	_flash()
	_refresh_marker()
	card_changed.emit()
	return true


func unseen_count() -> int:
	var n: int = 0
	for c: Dictionary in captures:
		if not bool(c["seen"]):
			n += 1
	return n


## Mark one picture as looked at. Takes the capture, not its index: the card can
## drop its oldest picture and shift every index.
func mark_seen(capture: Dictionary) -> void:
	if bool(capture["seen"]):
		return
	capture["seen"] = true
	_refresh_marker()
	card_changed.emit()


# --- Look -------------------------------------------------------------------

## The same arrival flash as every other thing the player builds (SpawnFlash).
func play_placed_flash(from_world: Vector2) -> void:
	var at := global_position + Vector2(0.0, _lift)
	_play(SpawnFlash.placed_tween.bind(from_world, at))


func _flash() -> void:
	_glow.fire(_FLASH_TIME)
	_play(func(host: Node, mat: ShaderMaterial) -> Tween:
		mat.set_shader_parameter(&"flash_color", SpawnFlash.BUILD_COLOR)
		mat.set_shader_parameter(&"flash_amount", 1.0)
		var tw := host.create_tween()
		tw.tween_property(mat, "shader_parameter/flash_amount", 0.0, _FLASH_TIME)
		return tw)


# Run one flash on a material of our own and drop the material after.
func _play(timeline: Callable) -> void:
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	var mat := ShaderMaterial.new()
	mat.shader = SpawnFlash.SHADER
	_sprite.material = mat
	_flash_tween = timeline.call(self, mat)
	_flash_tween.finished.connect(func() -> void: _sprite.material = null)


func _refresh_marker() -> void:
	if _marker != null:
		_marker.visible = unseen_count() > 0


func _setup_shadow() -> void:
	var mat := _shadow.material as ShaderMaterial
	var voff: float = float(mat.get_shader_parameter(&"visual_y_offset")) + _lift
	mat.set_shader_parameter(&"visual_y_offset", voff)
	# The lift is in the shader, so the engine's cull rect has to be told.
	ShadowCull.cover_offset(_shadow, voff)
	remove_child(_shadow)
	get_parent().add_child.call_deferred(_shadow)
	_shadow.add_to_group(&"shadow")
	_position_shadow.call_deferred()
	if _pathfinder == null:
		return
	mat.set_shader_parameter(&"roughness", _pathfinder.roughness_at(cell))
	var length: Variant = mat.get_shader_parameter(&"shadow_length")
	var toward: int = -1 if length != null and float(length) < 0.0 else 1
	var deltas: Vector3 = _pathfinder.shadow_altitude_deltas(cell, toward)
	var cutoff: float = 1000000.0
	if absf(deltas.x) > 0.25:
		cutoff = 16.0
	elif absf(deltas.y) > 0.25:
		cutoff = 48.0
	elif absf(deltas.z) > 0.25:
		cutoff = 80.0
	mat.set_shader_parameter(&"cutoff_x", cutoff)


func _position_shadow() -> void:
	if is_instance_valid(_shadow):
		_shadow.global_position = Vector2(
				roundf(global_position.x), roundf(global_position.y - 1.0))


# --- Occupant interface (TileGrid / Pathfinder duck-typed) ------------------

func occupant_kind() -> StringName:
	return KIND


## Walked around when there is a way round, stepped past when there is not.
func walk_penalty() -> float:
	return _WALK_PENALTY


# ----------------------------------------------------------------------------

## "There is something new on the card": a gold exclamation mark over the
## camera. Unshaded for the same reason as the glow.
class TrapMarker extends Node2D:
	func _init() -> void:
		var mat := CanvasItemMaterial.new()
		mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
		material = mat
		z_index = 1

	func _draw() -> void:
		draw_rect(Rect2(-2, -9, 4, 9), Palette.SHADOW)
		draw_rect(Rect2(-1, -8, 2, 4), Palette.ACCENT)
		draw_rect(Rect2(-1, -3, 2, 2), Palette.ACCENT)
