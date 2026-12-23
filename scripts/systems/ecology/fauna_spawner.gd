class_name FaunaSpawner
extends Node

# ============================================================================
# FaunaSpawner
# ============================================================================
#
# Puts the mountain's animals on it and ticks them.
#
# Two moments of ProceduralWorld's generation:
#   objects_planned     the scatter has written every cell's object_kind, so
#                       the shelter test (is a frailejón near?) can read it.
#                       Plan the homes here — pure grid work, no nodes.
#   generation_finished the pathfinder, the plants and the player exist.
#                       Instance the plan.
#
# How many: Σ suitability over the map's ground cells / 100 ×
# per_100_suitable_cells × the ecosystem's fauna_scale, rounded stochastically
# (floor + a Bernoulli on the fraction) so a species expected at 0.4 shows up on
# 40% of mountains instead of none. Where: drawn proportionally to suitability,
# without replacement, at least `min_home_spacing` apart.
#
# Its own RNG stream (seed ^ SEED_XOR_FAUNA): the object stream is shared with
# the balance simulator, and drawing from it here would reshuffle every plant
# after the animals were added.
#
# Not in the balance simulator: animals change nothing the sim measures.
# Animals never join `procedural_object` (ObjectPainter frees that group on
# regenerate) — this node despawns them.
#
# ============================================================================

# The TimeManager autoload's type, by path: its name does not resolve in a --script tool.
const _Clock := preload("res://scripts/systems/run/time_manager.gd")

const GROUP_NAME: StringName = &"fauna_spawner"
const SEED_XOR_FAUNA: int = 0x0FA0A0A1
## World px past the screen edge that still count as seen: an animal's sprite
## and shadow reach past its cell centre, and a cell straddling the edge must
## not pop.
const VIEW_MARGIN_PX: float = 32.0

@export var enabled: bool = true
## Multiplies every species' count and its max_per_map. A testing knob: 1 is the
## researched abundance, and the tools and tests plan at 1 whatever this says.
@export var abundance_scale: float = 1.0
@export var species: Array[AnimalSpeciesData] = [
	preload("res://resources/fauna/conejo.tres"),
]
## Where animals are parented: the y-sorted World, so they interleave with
## tiles and plants.
@export var entity_parent: Node2D = null

var rng := RandomNumberGenerator.new()
## [AnimalSpeciesData, Vector2i] pairs from the last plan, for tools and tests.
var plan: Array = []

var _pathfinder: Pathfinder = null
var _world: ProceduralWorld = null
var _player: GridWalker = null
var _live: Array[Animal] = []
var _activity: Dictionary = {}   # AnimalSpeciesData -> float, this frame


func _ready() -> void:
	add_to_group(GROUP_NAME)
	_pathfinder = get_tree().get_first_node_in_group(Pathfinder.GROUP_NAME) as Pathfinder
	_world = get_tree().get_first_node_in_group(&"procedural_world") as ProceduralWorld
	if _world != null:
		_world.objects_planned.connect(_on_objects_planned)
		_world.generation_finished.connect(_on_generation_finished)


func _exit_tree() -> void:
	despawn_all()


func live() -> Array[Animal]:
	return _live


func despawn_all() -> void:
	for a in _live:
		if is_instance_valid(a):
			a.free_shadow(true)
			a.free()
	_live.clear()


func _on_objects_planned(grid: TerrainGrid, _ctx: Dictionary) -> void:
	despawn_all()
	rng.seed = _world_seed() ^ SEED_XOR_FAUNA
	plan = plan_homes(grid, species, rng, abundance_scale) if enabled else []


func _on_generation_finished() -> void:
	spawn_plan()


func _world_seed() -> int:
	if _world == null:
		return 0
	var s: int = int(_world.get(&"seed_override"))
	if s != -1:
		return s
	var params: TerrainGenerationParams = _world.get(&"generation_params")
	return params.seed if params != null else 0


## Instances every planned animal on a still-walkable cell.
func spawn_plan() -> void:
	despawn_all()
	if not enabled or _pathfinder == null:
		return
	var parent: Node = entity_parent if entity_parent != null else self
	var env := environment()
	for entry: Array in plan:
		var data: AnimalSpeciesData = entry[0]
		var cell: Vector2i = entry[1]
		if not _pathfinder.is_walkable(cell) or data.scene == null:
			continue
		var a := data.scene.instantiate() as Animal
		if a == null:
			push_error("FaunaSpawner: '%s' scene is not an Animal." % data.id)
			continue
		parent.add_child(a)
		var stream := RandomNumberGenerator.new()
		stream.seed = rng.randi()
		a.setup(data, _pathfinder, stream, cell)
		# Asleep at this hour: start in the burrow rather than pop out and
		# walk home on the first frame.
		if not a.wants_out(data.activity(env.x, env.y > 0.5, env.z)):
			a.hide_now()
		_live.append(a)


func _process(delta: float) -> void:
	tick(delta)


func tick(delta: float) -> void:
	if _live.is_empty():
		return
	var player_cell := Pathfinder.NO_CELL
	if not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group(&"player") as GridWalker
	if _player != null:
		player_cell = _player.current_cell
	# Activity once per species per frame, not per animal.
	var env := environment()
	var view := view_rect()
	_activity.clear()
	for a in _live:
		var act: Variant = _activity.get(a.species)
		if act == null:
			act = a.species.activity(env.x, env.y > 0.5, env.z)
			_activity[a.species] = act
		a.tick(delta, player_cell, act, view)


## The world rect the camera shows, grown by VIEW_MARGIN_PX. From the
## viewport's canvas transform, not a camera node, so it holds for whichever
## camera is current (TutorialFire._screen_uv does the same).
func view_rect() -> Rect2:
	var vp := get_viewport()
	if vp == null:
		return Rect2()
	var size: Vector2 = vp.get_visible_rect().size
	if size.x <= 0.0 or size.y <= 0.0:
		return Rect2()
	var inv := vp.get_canvas_transform().affine_inverse()
	var r := Rect2(inv * Vector2.ZERO, Vector2.ZERO).expand(inv * size)
	return r.grow(VIEW_MARGIN_PX)


## (hour 0..24, 1 if the season is dry else 0, rain intensity 0..1).
## The clock, the season and the weather are read through the tree, not by
## autoload name: naming them would make this script fail to compile inside a
## --script tool (report_fauna builds a FaunaSpawner), see dev-notes/visitors.md.
## Missing pieces fall back to noon, dry, no rain.
func environment() -> Vector3:
	var hour: float = 12.0
	var dry: float = 1.0
	var clock := get_node_or_null(^"/root/TimeManager") as _Clock
	if clock != null:
		hour = clock.time_of_day * 24.0
	var seasons := get_node_or_null(^"/root/SeasonManager")
	if seasons != null:
		var p: SeasonProfile = seasons.call(&"current_profile")
		if p != null:
			dry = 1.0 if p.is_dry else 0.0
	return Vector3(hour, dry, WeatherModel.rain_in(get_tree()))


# ----------------------------------------------------------------------------
# Planning (static, grid only: tools and tests call it without a scene)
# ----------------------------------------------------------------------------

## Suitability of every candidate cell for `data`, as {Vector2i: float}.
## Candidates are flat or cube GROUND cells whose object (if any) can be
## stood beside: a rock or a frailejón occupies the cell, grass does not.
static func suitability_map(grid: TerrainGrid, data: AnimalSpeciesData) -> Dictionary:
	var out: Dictionary = {}
	var shelter: Dictionary = {}
	if data.shelter_bonus > 0.0 and not data.shelter_kinds.is_empty():
		shelter = _shelter_cells(grid, data)
	for y in grid.height:
		for x in grid.width:
			var c: TerrainCell = grid.at(x, y)
			if not c.is_level_ground():
				continue
			if c.object_kind != &"":
				var od := ObjectRegistry.data_for(c.object_kind)
				if od == null or not od.displaceable:
					continue
			var s: float = data.base_suitability(c.biome, c.altitude)
			if s <= 0.0:
				continue
			if shelter.has(Vector2i(x, y)):
				s *= 1.0 + data.shelter_bonus
			out[Vector2i(x, y)] = s
	return out


# Every cell within shelter_radius (Chebyshev) of a shelter-kind object.
static func _shelter_cells(grid: TerrainGrid, data: AnimalSpeciesData) -> Dictionary:
	var out: Dictionary = {}
	var r: int = data.shelter_radius
	for y in grid.height:
		for x in grid.width:
			if not data.shelter_kinds.has(grid.at(x, y).object_kind):
				continue
			for dy in range(-r, r + 1):
				for dx in range(-r, r + 1):
					out[Vector2i(x + dx, y + dy)] = true
	return out


## Expected individuals of `data` on `grid` given its suitability map.
static func expected_count(data: AnimalSpeciesData, suit: Dictionary, scale: float) -> float:
	var total: float = 0.0
	for s: float in suit.values():
		total += s
	return total / 100.0 * data.per_100_suitable_cells * scale


## [[AnimalSpeciesData, Vector2i], ...] for every species on this mountain.
static func plan_homes(grid: TerrainGrid, list: Array[AnimalSpeciesData],
		stream: RandomNumberGenerator, abundance: float = 1.0) -> Array:
	var out: Array = []
	var eco: EcosystemProfile = grid.ecosystem
	for data in list:
		var scale: float = eco.fauna_scale_for(data.id) if eco != null else 0.0
		if scale <= 0.0:
			continue
		var suit := suitability_map(grid, data)
		var expected := expected_count(data, suit, scale * abundance)
		var n: int = int(floor(expected))
		if stream.randf() < expected - float(n):
			n += 1
		n = mini(n, roundi(data.max_per_map * abundance))
		var cells: Array = suit.keys()
		cells.sort()   # dictionary order is insertion order; make it explicit
		var weights := PackedFloat32Array()
		var total: float = 0.0
		for c: Vector2i in cells:
			weights.append(suit[c])
			total += suit[c]
		var homes: Array[Vector2i] = []
		var tries: int = 0
		while homes.size() < n and total > 0.0 and tries < n * 50:
			tries += 1
			var pick: float = stream.randf() * total
			var i: int = 0
			while i < weights.size() - 1 and pick >= weights[i]:
				pick -= weights[i]
				i += 1
			var cell: Vector2i = cells[i]
			total -= weights[i]
			weights[i] = 0.0
			var spaced := true
			for h in homes:
				if TileGrid.chebyshev(h, cell) < data.min_home_spacing:
					spaced = false
					break
			if spaced:
				homes.append(cell)
		for h in homes:
			out.append([data, h])
	return out
