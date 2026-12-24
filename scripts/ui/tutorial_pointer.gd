class_name TutorialPointer
extends RefCounted

## Marks where the current FTUE step wants the player to act: a pulsing outline on
## one tile of ground, the plant on it pulsing toward white, or the HUD's journal
## button bobbing. What a step points at is TutorialController's (_pointer_for); this
## finds the actual tile and draws the mark. See dev-notes/ftue.md.

## What can be pointed at.
const WALK: StringName = &"walk"                 ## a tile a short walk away
const FRAILEJON: StringName = &"frailejon"       ## the nearest Espeletia
const NEW_PLANT: StringName = &"new_plant"       ## the nearest species not in the codex
const OPEN_GROUND: StringName = &"open_ground"   ## somewhere to plant
const FIRE: StringName = &"fire"                 ## the scripted fire
const JOURNAL_BUTTON: StringName = &"journal_button"

## How far the plant goes toward white at the top of the pulse. Never flat white,
## which would read as the build flash.
const PULSE_MAX: float = 0.35
const PULSE_PERIOD: float = 1.6
## The outline's opacity at the bottom of the pulse, as a share of its full one.
const _OUTLINE_LOW: float = 0.5
## The journal button's bob, in logical pixels.
const _BOB_PX: int = 2
## A click on the card answers with one stronger beat this long.
const _NUDGE_SECONDS: float = 0.9
const _NUDGE_PULSE: float = 0.75
const _NUDGE_BOB_PX: int = 4

## Walk costs (1 per flat step) searched for a target.
const _WALK_NEAR: float = 2.0
const _WALK_FAR: float = 6.0
const _PLANT_WALK: float = 30.0
const _GROUND_WALK: float = 4.0
## Seconds between searches while there is no target in view.
const _RETRY: float = 0.5
## How far inside the frame a target has to be to count as in view.
const _VIEW_INSET: float = 12.0

var pathfinder: Pathfinder
var player: Player
var codex: SpeciesCodex
var hud: HUD
var overlay: UXOverlay

var _target: StringName = &""
var _cell: Vector2i = Pathfinder.NO_CELL
var _plant: Frailejon = null
var _outline: CellOutline = null
var _time: float = 0.0
var _nudge: float = 0.0
var _retry: float = 0.0


## Per frame. `fire` is the scripted fire's cell; `covered` is the strip's rect on
## screen, which a tile must not hide under when there is another to pick.
func point_at(target: StringName, fire: Vector2i, covered: Rect2, delta: float) -> void:
	if target != _target:
		clear()
		_target = target
	if target == &"":
		return
	_time += delta
	_retry -= delta
	_nudge = maxf(0.0, _nudge - delta / _NUDGE_SECONDS)
	if target == JOURNAL_BUTTON:
		if hud != null and is_instance_valid(hud):
			hud.bob_journal(FieldJournal.cue_offset(_time, _NUDGE_BOB_PX if _nudge > 0.0 else _BOB_PX))
		return
	if _retry <= 0.0 and not (_still_good() and _in_view(_cell, Rect2())):
		_retry = _RETRY
		_aim(fire, covered)
	_draw_mark()


## The card was clicked: beat harder once, on whatever is marked.
func nudge() -> void:
	_nudge = 1.0


func clear() -> void:
	_drop_mark()
	if _target == JOURNAL_BUTTON and hud != null and is_instance_valid(hud):
		hud.bob_journal(0)
	_target = &""
	_time = 0.0
	_nudge = 0.0
	_retry = 0.0


## The marked tile, or NO_CELL.
func cell() -> Vector2i:
	return _cell


func _drop_mark() -> void:
	if _plant != null and is_instance_valid(_plant):
		_plant.set_highlight(0.0)
	_plant = null
	_cell = Pathfinder.NO_CELL
	if _outline != null and is_instance_valid(_outline):
		_outline.queue_free()
	_outline = null


func _draw_mark() -> void:
	# From 0, so it fades in with the line rather than popping on.
	var wave: float = 0.5 - 0.5 * cos(_time / PULSE_PERIOD * TAU)
	if _plant != null and is_instance_valid(_plant):
		_plant.set_highlight(maxf(PULSE_MAX * wave, _NUDGE_PULSE * _nudge))
	if _outline != null and is_instance_valid(_outline):
		_outline.self_modulate.a = maxf(lerpf(_OUTLINE_LOW, 1.0, wave), _nudge)


# Whether the mark still stands on what the step asks for.
func _still_good() -> bool:
	if _cell == Pathfinder.NO_CELL or _grid() == null:
		return false
	match _target:
		FRAILEJON, NEW_PLANT:
			return _plant != null and is_instance_valid(_plant)
		WALK, OPEN_GROUND:
			return _is_open(_cell) and _cell != player.current_cell
	return true


# Find the target afresh. With none, the old mark comes down only if it went bad: one
# that is merely off screen is still where to go.
func _aim(fire: Vector2i, covered: Rect2) -> void:
	if _grid() == null:
		return
	var found: Vector2i = Pathfinder.NO_CELL
	match _target:
		WALK:
			found = _pick_walk(covered)
		FRAILEJON, NEW_PLANT:
			found = _pick_plant()
		OPEN_GROUND:
			found = _pick_ground(covered)
		FIRE:
			found = fire
	if found == _cell or (found == Pathfinder.NO_CELL and _still_good()):
		return
	_drop_mark()
	if found == Pathfinder.NO_CELL:
		return
	_cell = found
	_plant = _grid().occupant_at(found) as Frailejon if _target in [FRAILEJON, NEW_PLANT] else null
	if overlay != null and is_instance_valid(overlay):
		_outline = CellOutline.new()
		_outline.color = Palette.ACCENT
		_outline.strength = 1.0
		overlay.add_child(_outline)
		_outline.show_cells([found], pathfinder)


## A short walk away and as near the frailejón as that gets: the next step is about it.
func _pick_walk(covered: Rect2) -> Vector2i:
	var toward: Vector2i = _pick_plant()
	if toward == Pathfinder.NO_CELL:
		toward = player.current_cell
	return _best_open(_WALK_NEAR, _WALK_FAR, toward, covered)


func _pick_ground(covered: Rect2) -> Vector2i:
	return _best_open(0.0, _GROUND_WALK, player.current_cell, covered)


# The open tile nearest `toward`, ties to the shorter walk; flat and in clear view first.
func _best_open(from_cost: float, to_cost: float, toward: Vector2i, covered: Rect2) -> Vector2i:
	var costs := pathfinder.walk_costs_from(player.current_cell, to_cost)
	var best: Vector2i = Pathfinder.NO_CELL
	var best_key := Vector3(INF, INF, INF)
	for c: Vector2i in costs:
		if c == player.current_cell or costs[c] < from_cost or not _is_open(c):
			continue
		var key := Vector3(float(not _in_view(c, covered)) * 2.0
				+ float(pathfinder.get_tile(c).rise_dir != Vector2i.ZERO),
				float(TileGrid.chebyshev(c, toward)), costs[c])
		if key < best_key:
			best_key = key
			best = c
	return best


# The plant that is the shortest walk away. Identifying walks the player over, so one
# across a river would be a trek.
func _pick_plant() -> Vector2i:
	var costs := pathfinder.walk_costs_from(player.current_cell, _PLANT_WALK)
	var best: Vector2i = Pathfinder.NO_CELL
	var best_cost: float = INF
	for kind: StringName in ObjectRegistry.kinds():
		if not _wanted(kind):
			continue
		var occupants: Dictionary = _grid().occupants_of_kind(kind)
		for c: Vector2i in occupants:
			if costs.get(c, INF) < best_cost and occupants[c] is Frailejon:
				best_cost = costs[c]
				best = c
	return best


func _wanted(kind: StringName) -> bool:
	if _target != NEW_PLANT:
		return ObjectRegistry.is_espeletia(kind)
	return ObjectRegistry.plant_for(kind) != null \
			and (codex == null or not is_instance_valid(codex) or not codex.is_known(kind))


func _is_open(c: Vector2i) -> bool:
	return pathfinder.is_walkable(c) and _grid().occupant_at(c) == null \
			and not FireManager.is_burning(c)


func _in_view(c: Vector2i, covered: Rect2) -> bool:
	var view := player.get_viewport()
	var at: Vector2 = view.get_canvas_transform() * pathfinder.cell_visual_center(c)
	return view.get_visible_rect().grow(-_VIEW_INSET).has_point(at) \
			and not covered.grow(_VIEW_INSET).has_point(at)


func _grid() -> TileGrid:
	if pathfinder == null or not is_instance_valid(pathfinder) \
			or player == null or not is_instance_valid(player):
		return null
	return pathfinder.grid()
