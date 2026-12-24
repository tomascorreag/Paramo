class_name PlayerCamera
extends Camera2D

## The player's follow camera, and the opening pan that hands over to it.
##
## Following is the engine's own parenting plus position smoothing; the only thing
## written per frame is the local Y, so the frame rides the player's visual lift.
##
## The pan runs under the title: detached from the player (top_level), it starts on
## the summit lake and moves straight DOWN to wherever the player is standing by
## then. The sideways jump from the lake to the player is snap_over_player(), which
## TitleIntro calls while its curtain is solid, so every motion seen is vertical.
##
## Player calls tick() after its own movement rather than this having a _process:
## the pan aims at the rest pose that movement has just written.

## Added to the lift. Negative Y puts the player slightly above centre and leaves
## more headroom below.
const TARGET_OFFSET_Y: float = -10.0

## Where the camera sits locally when following. Kept current during the pan too,
## because that is what the pan is aiming at.
var _target_local_y: float = 0.0

var _panning: bool = false
## False while the language gate holds the pan at its start pose.
var _pan_running: bool = true
var _pan_elapsed: float = 0.0
var _pan_duration: float = 0.0
var _pan_eased_prev: float = 0.0


## The player's sprite moved up or down by `lift` (altitude and sort offset).
func set_lift(lift: float) -> void:
	_target_local_y = lift + TARGET_OFFSET_Y
	if not _panning:
		position.y = _target_local_y


## Where the camera belongs in the world when following: the target of the pan. If
## the player walks during it, the landing point follows. Built from the cached
## local target, which already includes y_visual_diff, so a mid-step tile snap does
## not bleed through.
func rest_world() -> Vector2:
	return (get_parent() as Node2D).global_position + Vector2(0.0, _target_local_y)


## Start panning from `from` (world space) to the player over `duration` seconds.
## `held` arms the start pose and waits for release_pan().
func begin_pan(from: Vector2, duration: float, held: bool) -> void:
	_panning = true
	_pan_running = not held
	_pan_elapsed = 0.0
	_pan_duration = duration
	_pan_eased_prev = 0.0
	position_smoothing_enabled = false
	top_level = true
	position = from


## True until the pan hands the camera back (or is skipped). The FTUE waits on this
## so its first line lands on a still camera.
func is_panning() -> bool:
	return _panning


## Let a held pan go. TitleIntro calls it on the language pick, so the pan begins
## exactly as the cinematic does. No-op when it was never held.
func release_pan() -> void:
	_pan_running = true


## Move the camera's X over the player, unseen. See the header.
func snap_over_player() -> void:
	if _panning:
		position.x = rest_world().x


## End the pan now, for a player who skipped the title. No-op when it is over.
func finish_pan() -> void:
	if not _panning:
		return
	position = rest_world()
	_hand_back()


func tick(delta: float) -> void:
	if not _panning or not _pan_running:
		return
	_pan_elapsed += delta
	# Y only: X starts at the lake's and is corrected by snap_over_player().
	var target_y: float = rest_world().y
	if _pan_elapsed >= _pan_duration:
		position.y = target_y
		_hand_back()
		return
	var t: float = _pan_elapsed / _pan_duration
	# Sine ease-in/out: -0.5 * (cos(PI*t) - 1) in [0, 1].
	var eased: float = -0.5 * (cos(PI * t) - 1.0)
	# The share of the REMAINING gap to close this frame. The same as a fixed sine
	# curve while the target stands still, and it tracks a moving one smoothly,
	# because k applies to the current gap and not to a stale start point.
	var k: float = (eased - _pan_eased_prev) / maxf(1.0 - _pan_eased_prev, 0.0001)
	position.y = lerpf(position.y, target_y, k)
	_pan_eased_prev = eased


# Order matters: re-enable smoothing and reset it while the camera is still at its
# world-space endpoint, so the smoothed view is seeded there. Then drop top_level
# and write the local target.
func _hand_back() -> void:
	position_smoothing_enabled = true
	reset_smoothing()
	top_level = false
	position = Vector2(0.0, _target_local_y)
	_panning = false
