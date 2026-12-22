class_name Rock
extends CellProp

# ============================================================================
# Rock
# ============================================================================
#
# Boulder. Placed by ObjectPainter after a TerrainGenerator object pass. Blocks
# movement on its cell and is otherwise inert: no growth, no clock.
#
# ============================================================================


# Index into `data.variants`. The procgen pass picks deterministically by
# hashing (seed, x, y); manual placement defaults to 0.
@export var rock_variant: int = 0

## Source-of-truth metadata for this kind. The scene wires this to
## res://resources/objects/rock.tres so the inspector shows the data slot
## and the painter doesn't need to inject it.
@export var data: WorldObjectData


func _ready() -> void:
	# Variant index is clamped against the actual array length so a stale
	# `rock_variant` (e.g. authored when there were 4 variants but now only
	# 3 exist) doesn't crash the spawn.
	if data != null and data.variants.size() > 0:
		var idx: int = clampi(rock_variant, 0, data.variants.size() - 1)
		_sprite.texture = data.variants[idx]
		_shadow.texture = data.variants[idx]
	_sprite.flip_h = (data != null and data.randomize_flip_h and randf() < 0.5)
	# Slight per-instance jitter so cluster placements don't render in a rigid
	# grid pattern. Same approach as frailejon — small enough to stay aligned.
	_sprite.position = Vector2(randi_range(-3, 3), randi_range(-2, 0))
	_settle()


func occupant_kind() -> StringName:
	return &"rock"


func blocks_movement() -> bool:
	return true
