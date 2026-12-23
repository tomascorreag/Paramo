class_name ShadowTaper
extends RefCounted

## Where a ground shadow (shadow_oval.gdshader) stops because the ground under it
## does: the taper runs across up to three neighbouring cells, and the first one
## at another altitude cuts it off at that cell's near edge.

## Screen px along the taper from the caster's cell centre to its edge, and
## across each cell after it.
const HALF_CELL_W: float = 16.0
const CELL_W: float = 32.0
## Further than any shadow reaches.
const NO_CLIP: float = 1000000.0

## Tolerates float noise on half-integer altitudes. The sentinel deltas of empty
## or unwalkable cells (99.0) trip it too.
const _SAME_ALTITUDE: float = 0.25


## Which way the shadow points: the sign of the material's `shadow_length`.
static func direction(mat: ShaderMaterial) -> int:
	var length: Variant = mat.get_shader_parameter(&"shadow_length")
	return -1 if length != null and float(length) < 0.0 else 1


## `cutoff_x` for the deltas Pathfinder.shadow_altitude_deltas returns, nearest
## cell first; `no_clip` when all three are level with the caster.
static func cutoff(deltas: Vector3, no_clip: float = NO_CLIP) -> float:
	for i in 3:
		if absf(deltas[i]) > _SAME_ALTITUDE:
			return HALF_CELL_W + i * CELL_W
	return no_clip
