class_name MotionSheetWalker
extends GridWalker

# ============================================================================
# MotionSheetWalker
# ============================================================================
#
# A GridWalker drawn from a baked MotionSheet (scripts/tools/bake_motion_sheet.gd)
# instead of an hframes strip, and moved by the sheet's ROOT MOTION instead of a
# step timer.
#
# How the two halves meet: GridWalker still owns the step — which cell, the
# altitude lerp, the y-sort snap, the shadow. It asks `_next_step_t` how far
# through the step the walker is; this class answers with the distance the
# animation's root has travelled since the step began, divided by the step's
# screen length. So the step is over exactly when the art says the feet have
# arrived, and a hop's airborne frames carry the shadow along the ground while
# the crouch frames hold it still.
#
# Rendering: one Sprite2D in region mode over the sheet's atlas. A frame change
# writes region_rect and offset (~12 times a second); nothing per pixel, no
# extra canvas items, and the quad is the trimmed ink (9x8 for the conejo, not
# the source's 32x32 cell).
#
# The walker's frame numbering is GridWalker's: facing * frames_per_dir + k.
# Animation `<move_anim_prefix><facing suffix>` supplies facing's frames, and
# k = 0 doubles as the standing pose, so a walk-in-place sheet with no root
# motion works here too (it is then time-driven, exactly like GridWalker).
#
# Requirement on the art: a cell step must be a whole number of cycles
# (conejo: a hop travels (8, 4), a cell is (16, 8), two hops per cell). bind()
# warns otherwise; test_motion_sheet asserts it for every shipped sheet.
#
# ============================================================================

const FACING_SUFFIX: PackedStringArray = ["sw", "se", "ne", "nw"]

@export var sheet: MotionSheet
@export var move_anim_prefix: String = "hop_"
## Standing pose per facing, `<idle_anim_prefix><suffix>`, first frame. A sheet
## without one stands on its move animation's first frame.
@export var idle_anim_prefix: String = "idle_"

# Baked frame index per GridWalker frame (facing * frames_per_dir + k).
var _frame_table: PackedInt32Array = PackedInt32Array()
# Baked standing frame per facing.
var _idle_table: PackedInt32Array = PackedInt32Array()
# Per facing: the cycle's root travel length in px (0 = in place).
var _cycle_len: PackedFloat32Array = PackedFloat32Array()
# Per GridWalker frame: root travel length at that frame within its cycle.
var _root_len: PackedFloat32Array = PackedFloat32Array()
var _step_anim_start: int = 0
var _step_len: float = 0.0
# Animation frames the current step lasts (whole cycles); 0 = time-driven.
var _step_frames: int = 0
var _baked_written: int = -1


func bind(pathfinder: Pathfinder, sprite: Sprite2D, shadow: Sprite2D = null) -> void:
	_build_tables()
	if sprite != null and sheet != null:
		sprite.texture = sheet.texture
		sprite.hframes = 1
		sprite.vframes = 1
		sprite.centered = false
		sprite.region_enabled = true
	_baked_written = -1
	super.bind(pathfinder, sprite, shadow)


func _build_tables() -> void:
	_frame_table.clear()
	_idle_table.clear()
	_cycle_len.clear()
	_root_len.clear()
	if sheet == null:
		push_error("MotionSheetWalker: no sheet.")
		return
	var n: int = -1
	for f in 4:
		var a := sheet.anim_index(move_anim_prefix + FACING_SUFFIX[f])
		if a < 0:
			push_error("MotionSheetWalker: sheet has no '%s%s'." % [move_anim_prefix, FACING_SUFFIX[f]])
			return
		var len_a: int = sheet.anim_lengths[a]
		if n >= 0 and len_a != n:
			push_error("MotionSheetWalker: '%s' animations differ in length (%d vs %d)."
					% [move_anim_prefix, len_a, n])
			return
		n = len_a
		var idle := sheet.anim_index(idle_anim_prefix + FACING_SUFFIX[f])
		_idle_table.append(sheet.anim_starts[idle] if idle >= 0 else sheet.anim_starts[a])
		_cycle_len.append(sheet.anim_cycle_roots[a].length())
		for k in len_a:
			var baked: int = sheet.anim_starts[a] + k
			_frame_table.append(baked)
			_root_len.append(sheet.roots[baked].length())
	walk_frames_per_dir = n
	# All four facings play at the first one's rate; a sheet that wants
	# different rates per facing would need GridWalker to tick per facing.
	walk_fps = sheet.anim_fps[sheet.anim_index(move_anim_prefix + FACING_SUFFIX[0])]


## Root travel per cycle for `facing`, as a vector. ZERO = in place.
func cycle_travel(f: int) -> Vector2:
	if sheet == null:
		return Vector2.ZERO
	return sheet.anim_cycle_roots[sheet.anim_index(move_anim_prefix + FACING_SUFFIX[f])]


func _on_step_started(cell: Vector2i, kind: int) -> void:
	_step_anim_start = _anim_index
	_step_len = _step_to_world.distance_to(_step_from_world)
	var f: int = DIR_TO_FACING.get(_step_to_cell - _step_from_cell, _facing)
	_step_frames = 0
	if f < _cycle_len.size() and _cycle_len[f] > 0.0 and _step_len > 0.0:
		var cycles: float = _step_len / _cycle_len[f]
		if absf(cycles - roundf(cycles)) > 0.001:
			push_warning("MotionSheetWalker: a step is %.2f cycles of '%s%s'; the art will slide."
					% [cycles, move_anim_prefix, FACING_SUFFIX[f]])
		_step_frames = maxi(int(roundf(cycles)), 1) * maxi(walk_frames_per_dir, 1)
	_on_motion_step_started(cell, kind)


## Subclass hook in place of _on_step_started, which this class uses.
func _on_motion_step_started(_cell: Vector2i, _kind: int) -> void:
	pass


func _next_step_t(delta: float) -> float:
	var f: int = _facing
	if f >= _cycle_len.size() or _cycle_len[f] <= 0.0 or _step_len <= 0.0 \
			or _step_is_climb:
		# In place, or a test grid with no world positions, or a ladder (whose
		# L-shaped path is not the art's straight line): time-driven.
		return super._next_step_t(delta)
	var n: int = maxi(walk_frames_per_dir, 1)
	var frames: int = _anim_index - _step_anim_start
	var dist: float = float(frames / n) * _cycle_len[f] + _root_len[f * n + frames % n]
	return minf(dist / _step_len, 1.0)


func _step_time_left() -> float:
	if _step_frames <= 0 or _step_is_climb:
		return super._step_time_left()
	var frames: int = _step_frames - (_anim_index - _step_anim_start)
	return maxf(float(frames) / maxf(walk_fps, 0.001) - _anim_accum, 0.0) + STEP_TIME_EPSILON


# Root-driven steps end when their cycles have played out, not when the root
# arrives: the hop's last frame is already at full travel (landed, crouching).
func _step_done() -> bool:
	if _step_frames <= 0 or _step_is_climb:
		return super._step_done()
	return _anim_index - _step_anim_start >= _step_frames


## Standing still: the facing's standing pose rather than the move's first frame.
func _rewind_anim() -> void:
	super._rewind_anim()
	if not _stepping and _facing < _idle_table.size():
		_show_baked(_idle_table[_facing])


func _write_sprite_frame(frame: int) -> void:
	if _sprite == null or frame < 0 or frame >= _frame_table.size():
		return
	_show_baked(_frame_table[frame])


func _show_baked(baked: int) -> void:
	if _sprite == null or baked == _baked_written:
		return
	_baked_written = baked
	_sprite.region_rect = sheet.regions[baked]
	_sprite_frame_offset = sheet.offsets[baked]
	_write_sprite_offset()
