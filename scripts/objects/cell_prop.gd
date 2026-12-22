class_name CellProp
extends WorldOccupant

# ============================================================================
# CellProp
# ============================================================================
#
# A WorldOccupant that is one sprite on one cell with a teardrop shadow: plants
# (Frailejon), boulders (Rock), the camera trap. The scene needs a `Sprite2D`
# and a `Shadow` child, the latter's shadow_oval material local to the scene.
#
# The spawner sets `cell` BEFORE add_child. The subclass's _ready picks the
# texture and any jitter, then calls `_settle()`, which does what they all share.
# Nothing here moves afterwards, so the ground is sampled once.
#
# ============================================================================


## Cell on the TileGrid this stands on.
var cell: Vector2i

@onready var _sprite: Sprite2D = $Sprite2D
@onready var _shadow: Sprite2D = $Shadow

# Screen-space rise of the cell's surface over the altitude-0 plane (<= 0).
var _lift: float = 0.0


func occupied_cells() -> Array[Vector2i]:
	return [cell]


## Raise the art to the cell's altitude, put the shadow on the ground, claim the
## cell. The node itself stays in the altitude-0 frame, which is its y-sort key.
func _settle() -> void:
	if pathfinder() != null:
		_lift = -_pathfinder.altitude_center(cell) * Pathfinder.HALF_STEP_PX
	_sprite.offset.y += _lift
	_ground_shadow()
	claim_cells()


## The arrival animation of something the player just placed, spreading away from
## where they stand (see SpawnFlash).
func play_placed_flash(_from_world: Vector2) -> void:
	pass


# The shadow becomes a sibling so it y-sorts on its own; _exit_tree frees it.
func _ground_shadow() -> void:
	if not is_instance_valid(_shadow):
		return
	remove_child(_shadow)
	get_parent().add_child.call_deferred(_shadow)
	_shadow.add_to_group(&"shadow")
	_position_shadow.call_deferred()

	var mat := _shadow.material as ShaderMaterial
	if mat == null or _pathfinder == null:
		return
	# Lifted in the shader, not by Sprite2D.offset: the teardrop shader rebuilds
	# VERTEX from `sprite_offset`, and a moved quad falls outside its normalised
	# space and vanishes. The engine's cull rect then has to be told.
	var base: Variant = mat.get_shader_parameter(&"visual_y_offset")
	var y_offset: float = (float(base) if base != null else 0.0) + _lift
	mat.set_shader_parameter(&"visual_y_offset", y_offset)
	ShadowCull.cover_offset(_shadow, y_offset)
	mat.set_shader_parameter(&"roughness", _pathfinder.roughness_at(cell))
	mat.set_shader_parameter(&"cutoff_x", ShadowTaper.cutoff(
			_pathfinder.shadow_altitude_deltas(cell, ShadowTaper.direction(mat))))


# Deferred: the spawner positions this node after add_child.
func _position_shadow() -> void:
	if is_instance_valid(_shadow):
		_shadow.global_position = (global_position + _sprite.position
				- Vector2(0.0, 1.0)).round()


func _exit_tree() -> void:
	if is_instance_valid(_shadow):
		_shadow.queue_free()
	super()
