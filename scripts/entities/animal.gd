class_name Animal
extends MotionSheetWalker

# ============================================================================
# Animal
# ============================================================================
#
# A wild animal: stands, looks about, hops to somewhere near its home cell,
# and bolts when the player comes close. Presentation only — it tramples
# nothing, eats nothing and is not in the balance simulator, so adding or
# retuning fauna cannot move a balance number.
#
# Ticked by FaunaSpawner (its own _process is off), for the same reason the
# visitors are: one defined update order, and one place that knows the
# player's cell, so the flee check is a subtraction rather than a group lookup
# per animal per frame.
#
# Routing: a wander picks from the cells within `home_radius` walk cost of home
# (one bounded Dijkstra, cached until the graph changes) and paths there with
# A*. Paths that use a ladder are refused: a rabbit does not climb one.
#
# ============================================================================

enum State { IDLE, MOVING, FLEEING, HOMING, HIDING, HIDDEN }

## Seconds a fade in or out takes (AnimalSpeciesData.Appearance.FADE).
const FADE_SECONDS: float = 0.5

## An animal that is out stays out until activity drops this far below its
## threshold, so live rain noise around the threshold cannot make it bob in
## and out of its burrow.
const HYSTERESIS: float = 0.05
## How far (walk cost) an animal whose home is on screen looks for an
## off-screen cell to go in at.
const HIDE_SEARCH_RADIUS: float = 14.0
## Seconds before an animal that found no way off screen tries again.
const HIDE_RETRY: float = 2.0

var species: AnimalSpeciesData
var home_cell: Vector2i = Vector2i.ZERO
var state: int = State.IDLE

## Each animal comes out when the species' activity exceeds its own threshold,
## drawn uniformly at spawn: so the fraction of a population that is out IS the
## activity value, and each individual keeps a stable temperament (the early
## riser stays the early riser) instead of re-rolling every frame.
var activity_threshold: float = 0.5

var _idle_left: float = 0.0
var _home_reach: Array[Vector2i] = []
var _graph_dirty: bool = false
var _base_fps: float = 8.0
var _flee_cooldown: float = 0.0
var _hide_retry: float = 0.0
var _alpha: float = 1.0
var _shadow_color: Color = Palette.with_alpha(Palette.at(0), 0.0)


func setup(data: AnimalSpeciesData, pathfinder: Pathfinder, stream: RandomNumberGenerator,
		home: Vector2i) -> void:
	species = data
	rng = stream
	home_cell = home
	set_process(false)
	bind(pathfinder, get_node_or_null(^"Sprite2D") as Sprite2D,
			get_node_or_null(^"Shadow") as Sprite2D)
	if is_instance_valid(_shadow):
		# Smaller body, shorter shadow: the day/night controller scales a
		# shadow's length by this.
		_shadow.set_meta(&"shadow_scale", 0.4)
	if _shadow_material != null:
		_shadow_color = _shadow_material.get_shader_parameter(&"shadow_color")
	_base_fps = walk_fps
	place_at(home)
	face(rng.randi_range(FACING_SW, FACING_NW))
	_idle_left = rng.randf_range(0.0, species.idle_max)
	activity_threshold = rng.randf()
	if not pathfinder.graph_changed.is_connected(_on_graph_changed):
		pathfinder.graph_changed.connect(_on_graph_changed)


func _exit_tree() -> void:
	if _pathfinder != null and _pathfinder.graph_changed.is_connected(_on_graph_changed):
		_pathfinder.graph_changed.disconnect(_on_graph_changed)
	free_shadow()


# O(1) per signal: a fence run emits one per tile (CLAUDE.md, Performance).
func _on_graph_changed() -> void:
	_graph_dirty = true


## Start in the burrow (spawning at an hour the animal is not out).
func hide_now() -> void:
	stop()
	walk_fps = _base_fps
	state = State.HIDDEN
	_set_alpha(0.0)


func is_out() -> bool:
	return state != State.HIDDEN


## Whether an animal with this threshold wants to be out at `activity`.
func wants_out(activity: float) -> bool:
	if state == State.HIDDEN or state == State.HIDING:
		return activity > activity_threshold
	return activity > activity_threshold - HYSTERESIS


## Whether `cell` is drawn inside `view` (world space, already grown by the
## caller's margin). An empty `view` sees nothing, so a
## headless caller with no camera gets the plain in-place behaviour.
func cell_seen(cell: Vector2i, view: Rect2) -> bool:
	if not view.has_area():
		return false
	return view.has_point(_pathfinder.cell_visual_center(cell))


## One frame. `player_cell` is Pathfinder.NO_CELL when there is no player;
## `activity` is the species' activity now (AnimalSpeciesData.activity);
## `view` is the world rect the camera shows, grown by a margin
## (FaunaSpawner.view_rect). What may happen inside it is species.appearance.
func tick(delta: float, player_cell: Vector2i, activity: float = 1.0,
		view: Rect2 = Rect2()) -> void:
	var out := wants_out(activity)
	if state == State.HIDDEN:
		# Underground: one comparison, plus a rect test when it wants out.
		if out:
			var seen := cell_seen(home_cell, view)
			if not seen or (species.appearance == AnimalSpeciesData.Appearance.FADE
					and not _is_threat(player_cell, home_cell)):
				_emerge(seen)
		return

	if _graph_dirty:
		_graph_dirty = false
		_home_reach.clear()
		if is_moving() and not path_is_valid():
			stop()

	_hide_retry -= delta
	if not out:
		# Gone the moment nobody can see it, wherever it is.
		if not cell_seen(current_cell, view):
			hide_now()
			return
		if state == State.HIDING:
			# The hop in progress lands before the body starts to go.
			if is_moving():
				tick_movement(delta)
			else:
				_set_alpha(_alpha - delta / FADE_SECONDS)
				if _alpha <= 0.0:
					hide_now()
			return
		# A flight finishes first: home may be behind the player.
		if state != State.FLEEING and (state != State.HOMING or not is_moving()) \
				and _hide_retry <= 0.0:
			if species.appearance == AnimalSpeciesData.Appearance.FADE:
				_head_home()
			else:
				_head_off_screen(view)
	elif state == State.HOMING or state == State.HIDING:
		state = State.MOVING   # changed its mind; arrival makes it idle

	if _alpha < 1.0 and state != State.HIDING:
		_set_alpha(_alpha + delta / FADE_SECONDS)

	_flee_cooldown -= delta
	if state != State.FLEEING and state != State.HOMING and state != State.HIDING \
			and _flee_cooldown <= 0.0 and _is_threat(player_cell, current_cell):
		# Cornered (nowhere farther to run) must not re-search every frame.
		if not _flee_from(player_cell):
			_flee_cooldown = 1.0

	tick_movement(delta)

	if is_moving() or state == State.HOMING or state == State.HIDING:
		return
	_idle_left -= delta
	if _idle_left > 0.0:
		return
	_idle_left = rng.randf_range(species.idle_min, species.idle_max)
	if rng.randf() < species.look_chance:
		face(rng.randi_range(FACING_SW, FACING_NW))
	else:
		_wander()


func _on_arrived() -> void:
	if state == State.HOMING or state == State.HIDING:
		return   # tick() takes it from here
	if state == State.FLEEING:
		walk_fps = _base_fps
		# Catch its breath before anything else.
		_idle_left = species.idle_max
	state = State.IDLE


## Close enough for the player at `player_cell` to scare an animal on `cell`.
func _is_threat(player_cell: Vector2i, cell: Vector2i) -> bool:
	if species.flee_distance <= 0 or player_cell == Pathfinder.NO_CELL:
		return false
	var d: Vector2i = player_cell - cell
	return absi(d.x) + absi(d.y) <= species.flee_distance


## FADE, in view and wanting in: walk home and fade there, or fade on the spot
## when it is home already or there is no way back.
func _head_home() -> void:
	walk_fps = _base_fps
	if current_cell != home_cell and _go(home_cell):
		state = State.HOMING
	else:
		stop()
		state = State.HIDING


## OFF_SCREEN, in view and wanting in: walk home if home is out of view, else to the
## cheapest-to-reach cell out of view. Nothing in reach: carry on as if out
## and try again in HIDE_RETRY seconds.
func _head_off_screen(view: Rect2) -> void:
	walk_fps = _base_fps
	var target := Pathfinder.NO_CELL
	if not cell_seen(home_cell, view):
		target = home_cell
	else:
		var best: float = INF
		var costs := _pathfinder.walk_costs_from(current_cell, HIDE_SEARCH_RADIUS)
		for c: Vector2i in costs:
			if costs[c] < best and not cell_seen(c, view):
				best = costs[c]
				target = c
	if target != Pathfinder.NO_CELL and _go(target):
		state = State.HOMING
	else:
		_hide_retry = HIDE_RETRY
		if state == State.HOMING:
			stop()
			state = State.IDLE


## Out of its burrow, at home: from transparent when `seen`, at once when not.
func _emerge(seen: bool) -> void:
	place_at(home_cell)
	state = State.IDLE
	face(rng.randi_range(FACING_SW, FACING_NW))
	_idle_left = rng.randf_range(species.idle_min, species.idle_max)
	_hide_retry = 0.0
	_set_alpha(0.0 if seen else 1.0)
	visible = true


# The shadow is a sibling (GridWalker reparents it), so hiding the animal does
# not hide it, and DayNightSceneController owns its `visible` and
# `shadow_opacity` (it rewrites both with the sun). `shadow_color`'s alpha is
# the one shadow property nothing else writes.
func _set_alpha(v: float) -> void:
	_alpha = clampf(v, 0.0, 1.0)
	visible = _alpha > 0.0
	modulate.a = _alpha
	if _shadow_material != null:
		var c: Color = _shadow_color
		c.a *= _alpha
		_shadow_material.set_shader_parameter(&"shadow_color", c)


func _wander() -> void:
	if _home_reach.is_empty():
		var costs := _pathfinder.walk_costs_from(home_cell, species.home_radius)
		for c: Vector2i in costs:
			_home_reach.append(c)
	if _home_reach.size() < 2:
		return
	var target: Vector2i = _home_reach[rng.randi_range(0, _home_reach.size() - 1)]
	if target != current_cell and _go(target):
		state = State.MOVING


func _flee_from(threat: Vector2i) -> bool:
	var costs := _pathfinder.walk_costs_from(current_cell, species.flee_radius)
	var best := Pathfinder.NO_CELL
	var best_d: int = -1
	for c: Vector2i in costs:
		var d: int = absi(c.x - threat.x) + absi(c.y - threat.y)
		if d > best_d:
			best_d = d
			best = c
	if best == Pathfinder.NO_CELL or best == current_cell:
		return false
	if not _go(best):
		return false
	state = State.FLEEING
	walk_fps = _base_fps * species.flee_fps_scale
	return true


## Path to `target` without ladders. False when there is no such path.
func _go(target: Vector2i) -> bool:
	var path := _pathfinder.find_path(current_cell, target)
	if path.size() < 2:
		return false
	for i in range(1, path.size()):
		if _pathfinder.classify_step(path[i - 1], path[i]) == TileGrid.StepKind.LADDER:
			return false
	path.remove_at(0)
	follow_path(path)
	return true
