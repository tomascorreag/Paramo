class_name MotionSheet
extends Resource

# ============================================================================
# MotionSheet
# ============================================================================
#
# A sprite sheet baked for code-driven movement: every frame trimmed to its
# ink, packed into one small atlas, and stored with where to draw it relative
# to the character's ROOT (the ground point the game moves) and how far the
# root has travelled by that frame.
#
# Written by scripts/tools/bake_motion_sheet.gd from a JSON spec next to the
# source sheet. Never edit a baked .tres by hand: re-bake.
#
# Why root motion: the conejo was animated TRAVELLING (each hop lands 8 px
# further along), so a sheet played in place would snap back at every loop.
# The bake subtracts the travel from the art (the frame plays around a fixed
# root) and hands the travel to the code as numbers (`roots`). The game moves
# the root by exactly those numbers, so the drawn pixel is where the artist put
# it, while the path, the y-sort and the shadow follow the ground.
#
# A sheet that walks in place (the visitors) bakes with zero root motion: what
# it still gains is the trim (a 9x8 quad instead of a 32x32 one).
#
# Coordinates: pixels, y down, relative to the root. `offsets[i]` is the
# top-left of frame i's trimmed rect; `roots[i]` is the root's travel since the
# start of its cycle, so the art's position in the original sheet is
# root_at_cycle_start + roots[i] + offsets[i].
#
# ============================================================================

## The packed atlas of trimmed frames.
@export var texture: Texture2D

## Per baked frame: the frame's rect in `texture`. Frames whose pixels are
## identical share a rect.
@export var regions: Array[Rect2] = []
## Per baked frame: top-left of the trimmed art relative to the root.
@export var offsets: PackedVector2Array = PackedVector2Array()
## Per baked frame: root travel since its cycle's first frame.
@export var roots: PackedVector2Array = PackedVector2Array()

## Animations, as parallel arrays (index = animation).
@export var anim_names: PackedStringArray = PackedStringArray()
## First baked frame of each animation; its frames are contiguous.
@export var anim_starts: PackedInt32Array = PackedInt32Array()
@export var anim_lengths: PackedInt32Array = PackedInt32Array()
@export var anim_fps: PackedFloat32Array = PackedFloat32Array()
## Root travel of one whole cycle: where the next cycle's first frame stands.
## ZERO for an in-place animation.
@export var anim_cycle_roots: PackedVector2Array = PackedVector2Array()

## Source sheet this was baked from, for the round-trip test.
@export var source_path: String = ""
## Source frame index of each baked frame, for the round-trip test.
@export var source_frames: PackedInt32Array = PackedInt32Array()
## Where the root sat inside a source cell on each animation's first frame.
@export var pivot: Vector2i = Vector2i.ZERO
@export var source_frame_size: Vector2i = Vector2i.ZERO


func anim_index(anim_name: String) -> int:
	return anim_names.find(anim_name)


func frame_count() -> int:
	return regions.size()
