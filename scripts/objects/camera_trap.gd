class_name CameraTrap
extends CellProp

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
# Unlike a rock it does NOT block its cell: a one-cell tripod that could wall the
# player in would need the traversal validators, for nothing.
#
# ============================================================================

const KIND: StringName = &"camera_trap"
const GROUP: StringName = &"camera_trap"

## Trigger distance in tiles, in a straight line: the reach is round on the ground.
const RANGE: int = 5
## Ground further than this above or below (half-steps) is out of shot.
const ALTITUDE_RANGE: float = 4.0
## Seconds between pictures; also the gap before a second animal is caught.
const COOLDOWN: float = 15.0
## Seconds between looks at the animals.
const POLL: float = 0.25
## Pictures on the card; the oldest goes first. Twelve is what the viewer's fan holds.
const CARD_SIZE: int = 12
## Time of day (0..1) between which a picture is a colour one: 06:00 to 18:00, about where
## the real camera behind the conejo's pictures switches to infrared.
const DAYLIGHT := Vector2(0.25, 0.75)

const _WALK_PENALTY: float = 2.0
const _FLASH_TIME: float = 0.7
## Lens height over the cell centre, where the flash comes from.
const _LENS_PX: float = -10.0
## Ground the flash lights, in texels: half as wide again as an inspected plant's glow.
const _GLOW_SIZE := Vector2i(168, 96)

const _TEX_LEFT: Texture2D = preload("res://resources/objects/variants/camera_trap_left.tres")
const _TEX_RIGHT: Texture2D = preload("res://resources/objects/variants/camera_trap_right.tres")

## Something on the card changed: a new picture, or the animal in one was found.
signal card_changed

## Lens toward screen right. Set before add_child.
var faces_right: bool = false

## Oldest first. Each is {species: AnimalData, photo: TrapPhotoData,
## day: int (1-based), time: float (0..1), found: bool}.
var captures: Array[Dictionary] = []

var _glow: FlashGlow
var _marker: TrapMarker
var _poll_left: float = 0.0
var _cooldown_left: float = 0.0
# Instance ids of the animals already photographed on their current visit.
var _inside: Dictionary = {}
# TrapPhotoData → times this camera has shown it.
var _shown: Dictionary = {}
var _fauna: FaunaSpawner
var _flash_tween: Tween


func _ready() -> void:
	add_to_group(GROUP)
	var tex: Texture2D = _TEX_RIGHT if faces_right else _TEX_LEFT
	_sprite.texture = tex
	_shadow.texture = tex
	_settle()

	_glow = FlashGlow.new()
	_glow.extent = _GLOW_SIZE
	_glow.position.y = _lift + _LENS_PX
	add_child(_glow)
	_marker = TrapMarker.new()
	# Just clear of the top of the art (ink starts 5 px above the frame centre).
	_marker.position.y = _sprite.offset.y - 7.0
	add_child(_marker)
	_refresh_marker()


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
		_fauna = get_tree().get_first_node_in_group(FaunaSpawner.GROUP_NAME) as FaunaSpawner
		if _fauna == null:
			return
	watch(_fauna.live())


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
	return covers(a.current_cell)


## Whether the ground at `at` is in shot: near enough, and not far above or below. The half
## tile on the radius keeps a lone tile from sticking out at each of the four ends.
func covers(at: Vector2i) -> bool:
	return Vector2(at - cell).length() <= RANGE + 0.5 and (_pathfinder == null
			or absf(_pathfinder.altitude_center(at) - _pathfinder.altitude_center(cell))
					<= ALTITUDE_RANGE)


func area_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for c: Vector2i in TileGrid.block_around(cell, RANGE):
		if _pathfinder != null and _pathfinder.get_tile(c) != null and covers(c):
			out.append(c)
	return out


## The picture for this time of day (0..1): the one this camera has shown least, so none
## repeats before all of that half of the day's have been seen. A species with none for
## this half falls back on the others, which beats not tripping. Needs a photograph.
func photo_for(species: AnimalData, time: float) -> TrapPhotoData:
	var light: bool = time >= DAYLIGHT.x and time < DAYLIGHT.y
	var pool := species.trap_photos.filter(
			func(p: TrapPhotoData) -> bool: return p.daylight == light)
	if pool.is_empty():
		pool = species.trap_photos
	var best: TrapPhotoData = pool[0]
	for p: TrapPhotoData in pool:
		if int(_shown.get(p, 0)) < int(_shown.get(best, 0)):
			best = p
	return best


## Photograph `species`. False (and nothing happens) when it has no photographs:
## a flash with no picture behind it would read as a lost one.
func take_picture(species: AnimalData) -> bool:
	if species == null or species.trap_photos.is_empty():
		return false
	var photo := photo_for(species, TimeManager.time_of_day)
	_shown[photo] = int(_shown.get(photo, 0)) + 1
	captures.append({
		"species": species,
		"photo": photo,
		"day": TimeManager.day_count + 1,
		"time": TimeManager.time_of_day,
		"found": false,
	})
	if captures.size() > CARD_SIZE:
		captures.pop_front()
	_cooldown_left = COOLDOWN
	_flash()
	_refresh_marker()
	card_changed.emit()
	return true


func unfound_count() -> int:
	var n: int = 0
	for c: Dictionary in captures:
		if not bool(c["found"]):
			n += 1
	return n


## The player found the animal in one picture. Takes the capture, not its index: the card can
## drop its oldest picture and shift every index.
func mark_found(capture: Dictionary) -> void:
	if bool(capture["found"]):
		return
	capture["found"] = true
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
		_marker.visible = unfound_count() > 0


# --- Occupant interface -----------------------------------------------------

func occupant_kind() -> StringName:
	return KIND


func is_built() -> bool:
	return true


## Walked around when there is a way round, stepped past when there is not.
func walk_penalty() -> float:
	return _WALK_PENALTY


# ----------------------------------------------------------------------------

## "There is an animal to find on the card": a gold exclamation mark over the
## camera. Unshaded for the same reason as the glow.
class TrapMarker extends Node2D:
	const _ICON: Texture2D = preload("res://assets/sprites/UX/icons/exclamation.tres")

	func _init() -> void:
		var mat := CanvasItemMaterial.new()
		mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
		material = mat
		z_index = 1

	func _draw() -> void:
		# Standing on the node: the art fills the icon's rows, centred.
		draw_texture(_ICON, Vector2(-8, -16))
