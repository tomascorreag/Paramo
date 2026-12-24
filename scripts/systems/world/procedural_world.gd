@tool
class_name ProceduralWorld
extends Node

# Async-startup chunking budget. The runtime path (regenerate_async) paints /
# spawns this many grid rows per frame, awaiting a frame between batches, so the
# main thread never freezes for the whole pass. A 48-row grid completes in
# ~8 frames per phase. Tune up for fewer frames (longer per-frame hitch) or down
# for smoother but longer loads.
const PAINT_ROWS_PER_FRAME: int = 6
# A row budget no map reaches: the whole pass in one step.
const _ALL_ROWS: int = 0x7FFFFFFF
const SPAWN_ROWS_PER_FRAME: int = 6
# Extra frames the world is allowed to draw beneath the loading overlay before
# it fades — long enough for WebGL to compile the water / post-process
# shaders while still hidden, so the first visible frame doesn't stutter. Rain is
# not drawn while dry, so it warms itself (RainLayer._warm_up).
const SHADER_WARM_FRAMES: int = 3

# ============================================================================
# ProceduralWorld
# ============================================================================
#
# Editor-iterable orchestrator that runs TerrainGenerator + TerrainPainter
# against the layer stack of an inherited gameplay scene. Live in the scene
# tree alongside the World node; click the "Regenerate" button in the
# inspector to re-bake the map without leaving the editor.
#
# At runtime, generates in `_ready()` if `auto_generate_on_ready` is set.
#
# ============================================================================


## Emitted once the world is fully generated, painted, pathfound, populated, and
## the player is placed — i.e. the map is ready to play. A RunController listens
## here to kick off the season clock (start_run) only after the world exists.
## Fires at runtime from both regenerate() and regenerate_async(); harmless in
## the editor where nothing is connected.
signal generation_finished

## The scatter has decided what grows where (`grid` cells carry `object_kind`)
## but nothing is spawned yet. Synchronous: a listener may rewrite
## `grid.at(x, y).object_kind` and add cells to `spawn_ctx["mature"]` (a
## Dictionary of Vector2i -> true) before the first spawn step reads them. The
## game has no listener; the cinematic set dressing (CinematicSet) is one.
signal objects_planned(grid: TerrainGrid, spawn_ctx: Dictionary)

## The generator is done and nothing is painted yet. Synchronous: a listener
## may rewrite cells (kind, altitude, shape) and rerun the shore-mask pass. The
## game has no listener; the cinematic terrain overrides (CinematicSet) are one.
signal grid_generated(grid: TerrainGrid)


@export_group("Generation")
## Resource preset driving the generator. Edit the .tres in the inspector
## to tune values, swap `.tres` files to change biome / map style. If null
## at runtime, defaults are used (see TerrainGenerationParams).
@export var generation_params: TerrainGenerationParams
## Per-instance overrides for the most commonly-tweaked fields. Set to a
## non-default value to override the resource without forking it. The
## sentinel for "use the resource value as-is" is shown in the comments.
##
## seed_override = -1  → use generation_params.seed
@export var seed_override: int = -1
## ecosystem_override = &""  → ObjectPainter draws the ecosystem from the seed.
## Set to a profile id (`chingaza`, `guerrero`, `nevados`) to pin which real
## paramo this map is; level1 pins `chingaza` so the FTUE's frailejón is
## always on sale.
@export var ecosystem_override: StringName = &""

## The ecosystem the last generation placed — the pinned override, or the one
## ObjectPainter drew from the seed. Read by UnlockState.is_available (group
## `procedural_world`) to limit the shop to this mountain's species. Null
## until the object pass has run.
var ecosystem: EcosystemProfile = null

# The spawn cell ObjectPainter.begin_populate picked; (-1, -1) when no object pass ran this generation.
var _start_cell: Vector2i = Vector2i(-1, -1)

# A generation is running (see _claim_generation).
var _generating: bool = false

@export_group("Wiring")
## Ground TileMapLayers indexed by altitude. Drag the layers in low-to-high.
## Their `metadata/altitude` is used to bind cells to the correct layer.
@export var ground_layers: Array[TileMapLayer] = []
## Paint-only TileMapLayers used by the south-cliff skirt pass. Each layer's
## `metadata/altitude` is read the same way as `ground_layers`. These layers
## MUST NOT be wired into Pathfinder.tile_map_layers or LayerConfigurator.layers
## — keeping them out is what makes the cliff non-walkable. Typical setup:
## CliffN2..CliffN8 at altitudes -2, -4, -6, -8.
@export var cliff_layers: Array[TileMapLayer] = []
## Optional Pathfinder to rebuild after painting. Wire it on the procedural
## scene template; gameplay relies on it for click-to-move.
@export var pathfinder: Pathfinder
## Optional Player to reposition onto a walkable cell after generation.
## Without this, the player's authored position can land on a non-walkable
## or empty cell since terrain shape is random per seed.
##
## Not typed Player: that pulls in TitleIntro, which names an autoload, and this script
## would stop compiling in the --script tools that build a map.
@export var player: Node2D
## Optional World Node2D that ObjectPainter parents procedurally-spawned
## objects (rocks, future signage) under. When null, ObjectPainter is
## skipped at runtime and procedural objects don't appear. Editor-time
## regenerate also skips ObjectPainter (would need a Pathfinder, which is
## a placeholder in @tool mode).
@export var world: Node2D

@export_group("Runtime")
## When true, generates the map automatically on `_ready()` at game start.
@export var auto_generate_on_ready: bool = true
## When true, picks a fresh random seed at `_ready()` (before auto-generation),
## overwriting `seed_override` for this run so each launch produces a new map.
## Editor-time Regenerate is unaffected.
@export var randomize_seed_on_ready: bool = false
## Print a one-line "generated WxH, seed=N" summary on each regenerate.
## Default off; flip on when iterating on the generator.
@export var verbose_logs: bool = false
## When true, the runtime startup (regenerate_async) runs TerrainGenerator on a
## WorkerThreadPool task so the main thread keeps presenting frames (animated
## loading overlay) during generation. Requires the export template's thread
## support — enabled in the Web preset. Set false for a non-threaded build, where
## generation runs inline (a brief freeze behind the already-visible overlay).
## Editor-time Regenerate always runs synchronously regardless of this flag.
@export var use_threaded_generation: bool = true
## When true, the runtime startup shows the full-screen LoadingOverlay while it
## generates / paints / spawns, then fades it out. Disable to skip the overlay
## (e.g. when this scene is embedded inside another that owns its own loading UI).
@export var show_loading_overlay: bool = true
## Seconds the finished loading screen lingers (bar full) before fading out into
## whatever is behind it (the language gate on gameplay maps). Pure pacing: a
## fade that starts the instant the bar fills reads as an abrupt cut.
@export var overlay_linger: float = 1.0

@export_tool_button("Regenerate") var regenerate_action := regenerate
@export_tool_button("Clear") var clear_action := clear


# ----------------------------------------------------------------------------
# Lifecycle
# ----------------------------------------------------------------------------

func _enter_tree() -> void:
	if Engine.is_editor_hint():
		return
	# Discoverable by TitleIntro, which waits on generation_finished before
	# showing its language gate (so the boxes aren't drawn over the loading
	# overlay and clicks aren't accepted before the world exists).
	#
	# Joined in _enter_tree, NOT _ready: this node is ADDED in procedural_base,
	# so it sits after every inherited gameplay_base child in tree order and its
	# _ready runs after TitleIntro's. TitleIntro's group lookup then found
	# nothing and activated the gate over the loading screen. _enter_tree
	# propagates through the whole subtree before any _ready fires, so the
	# membership is visible no matter the ready order.
	add_to_group(&"procedural_world")


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	if randomize_seed_on_ready:
		# randi() is non-negative (0..2^32-1 mod int range), so it satisfies
		# the `seed_override >= 0` sentinel in _resolve_params.
		seed_override = randi()
	if auto_generate_on_ready:
		# Claim placement authority BEFORE generating so the player's own
		# deferred self-placement stands down (it would otherwise snap to the
		# authored node position, which differs from the spawn cell we pick in
		# _place_player_on_walkable — leaving global_position and current_cell
		# describing two different cells). Set synchronously here so the flag is
		# live before the player's deferred self-place runs at idle, regardless
		# of sibling _ready order.
		if player != null:
			player.call(&"defer_to_external_placement")
		# Fire-and-forget coroutine: spreads generation/paint/spawn across frames
		# (and offloads generation to a worker thread) so the browser tab stays
		# responsive on load instead of freezing through the whole pass. The
		# editor never reaches here (guarded above); the Regenerate button uses
		# the synchronous regenerate() path.
		regenerate_async()


# ----------------------------------------------------------------------------
# Public actions (wired to @export_tool_button)
# ----------------------------------------------------------------------------

## Everything in one call, for the editor button and the command-line tools. Refused, like
## regenerate_async, while a generation is running: wait for generation_finished.
func regenerate() -> void:
	if not _claim_generation():
		return
	# With unlimited rows and no worker thread, _generate never suspends, so this
	# has finished by the time the call returns.
	_end_generation(await _generate(null, _ALL_ROWS, _ALL_ROWS, false))


## The game's startup: the same map from the same seed, but generated on a worker
## thread where there is one and painted and planted a few rows per frame, behind a
## loading overlay.
func regenerate_async() -> void:
	if not _claim_generation():
		return
	var overlay: LoadingOverlay = null
	if show_loading_overlay:
		overlay = _spawn_overlay()
		# Let it render once before the heavy work, so the player sees it at once
		# rather than a black/last frame.
		await get_tree().process_frame
	_end_generation(await _generate(overlay, PAINT_ROWS_PER_FRAME, SPAWN_ROWS_PER_FRAME,
			use_threaded_generation))


# One generation at a time. A second one started between the frames of the first would
# paint into the same layers and leave a mix of two maps.
func _claim_generation() -> bool:
	if _generating:
		push_warning("ProceduralWorld: already generating; ignoring the second request.")
		return false
	_generating = true
	return true


# Released before the signal, so a listener may ask for the next map from it.
func _end_generation(built: bool) -> void:
	_generating = false
	if built:
		generation_finished.emit()


# Generate, paint, rebuild pathfinding, scatter objects, place the player. The
# painters keep their iteration order across chunk boundaries, so the row budgets
# change how many frames it takes and nothing else. False if there was no map to make.
func _generate(
	overlay: LoadingOverlay, paint_rows: int, spawn_rows: int, threaded: bool
) -> bool:
	var tile_set: TileSet = ground_layers[0].tile_set if not ground_layers.is_empty() else null
	if tile_set == null:
		push_error("ProceduralWorld: ground_layers is empty or its first layer has no TileSet.")
		if overlay != null:
			overlay.queue_free()
		return false

	var params: TerrainGenerationParams = _resolve_params()
	var layers_by_altitude: Dictionary = _build_layer_map()
	_validate_layer_ceiling(params, layers_by_altitude)

	if overlay != null:
		overlay.set_status("LOADING_TERRAIN")
	var grid: TerrainGrid = await _generate_grid(params, overlay, threaded)
	if grid == null:
		push_error("ProceduralWorld: terrain generation returned null — aborting.")
		if overlay != null:
			overlay.queue_free()
		return false
	grid_generated.emit(grid)

	# The playable grid + south-cliff skirt.
	if overlay != null:
		overlay.set_status("LOADING_PAINTING")
	var painter := TerrainPainter.new(
			grid, layers_by_altitude, tile_set, params)
	while not painter.step(paint_rows):
		if overlay != null:
			overlay.set_progress(0.30 + 0.40 * painter.progress())
		await get_tree().process_frame

	# Pathfinder is not a @tool script: from the editor's Regenerate button it is a
	# placeholder with no methods, so there the map is painted and nothing else.
	if pathfinder != null and not Engine.is_editor_hint():
		# Clip the walkable grid to the playable area, so the south-cliff skirt —
		# painted past the disc edge into the same Ground layers — doesn't expand the
		# pathfinder's bounds.
		pathfinder.bounds_clip = Rect2i(0, 0, params.width, params.height)
		pathfinder.rebuild()
		# After the rebuild: occupants claim cells on the fresh TileGrid.
		if world != null:
			if overlay != null:
				overlay.set_status("LOADING_PLANTING")
			var spawn_ctx: Dictionary = ObjectPainter.begin_populate(
					grid, world, pathfinder, params.seed,
					ObjectPainter.profile_by_id(ecosystem_override))
			ecosystem = grid.ecosystem
			_start_cell = spawn_ctx.get("spawn_cell", _start_cell)
			if not spawn_ctx.is_empty():
				objects_planned.emit(grid, spawn_ctx)
			while not ObjectPainter.spawn_step(spawn_ctx, spawn_rows):
				if overlay != null:
					overlay.set_progress(0.70 + 0.25 * ObjectPainter.spawn_progress(spawn_ctx))
				await get_tree().process_frame

	_place_player_on_walkable(grid)

	if verbose_logs:
		print(
			"ProceduralWorld: generated %dx%d, top altitude %d, seed %d."
			% [params.width, params.height, params.top_altitude, params.seed]
		)

	# Shader pre-warm: hold the overlay up while the just-painted world (water /
	# post-process materials) draws hidden, so WebGL compiles those
	# shaders before the player can see the map. Then linger (pacing — see
	# overlay_linger), fade out and free.
	if overlay != null:
		overlay.set_progress(1.0)
		for _i in SHADER_WARM_FRAMES:
			await get_tree().process_frame
		if overlay_linger > 0.0:
			await get_tree().create_timer(overlay_linger).timeout
		await overlay.fade_out()
		overlay.queue_free()

	return true


# Generates the grid, optionally on a worker thread. Threaded path: dispatch
# TerrainGenerator.generate (pure compute — no scene/global access, safe
# off-thread) to WorkerThreadPool and poll completion while yielding frames, so
# the overlay stays animated. Falls back to inline generation when threading is
# disabled or the task produced no result.
func _generate_grid(
	params: TerrainGenerationParams, overlay: LoadingOverlay, threaded: bool
) -> TerrainGrid:
	# Gate the worker-thread path on actual runtime thread capability, not just
	# the inspector flag: a single-threaded web export (no SharedArrayBuffer) has
	# no WorkerThreadPool workers, so add_task() would never complete and the
	# poll loop below would hang the loading screen forever. OS.has_feature(
	# "threads") is true in the current threaded build (behaviour unchanged) and
	# false in a single-threaded export, where we fall through to inline gen.
	if not (threaded and OS.has_feature("threads")):
		return TerrainGenerator.generate(params)

	var holder: Array = []
	var task_id: int = WorkerThreadPool.add_task(
		func() -> void: holder.append(TerrainGenerator.generate(params)),
		true, "terrain_generate"
	)
	while not WorkerThreadPool.is_task_completed(task_id):
		if overlay != null:
			# No measurable sub-progress from a single generate() call — drift
			# the bar toward the end of the generation band so it isn't frozen.
			overlay.pulse_toward(0.28)
		await get_tree().process_frame
	# Reap the handle (returns immediately; the task is already complete).
	WorkerThreadPool.wait_for_task_completion(task_id)

	if holder.is_empty():
		push_warning(
			"ProceduralWorld: threaded generation produced no grid; "
			+ "falling back to inline generation."
		)
		return TerrainGenerator.generate(params)
	return holder[0]


func _spawn_overlay() -> LoadingOverlay:
	var overlay := LoadingOverlay.new()
	add_child(overlay)
	return overlay


# Validates the layer ceiling: cells generated above the tallest layer's
# altitude have no place to be painted and silently disappear (the painter logs
# a per-cell warning, but by then the map is already half-rendered). Surface
# this up-front so the author sees a single clear message instead of N painter
# warnings.
func _validate_layer_ceiling(
	params: TerrainGenerationParams, layers_by_altitude: Dictionary
) -> void:
	var max_layer_alt: int = -1
	for alt in layers_by_altitude.keys():
		if int(alt) > max_layer_alt:
			max_layer_alt = int(alt)
	if max_layer_alt >= 0 and params.top_altitude > max_layer_alt:
		push_warning(
			"ProceduralWorld: top_altitude=%d exceeds tallest TileMapLayer altitude=%d. "
			% [params.top_altitude, max_layer_alt]
			+ "Cells above %d will not be painted. " % max_layer_alt
			+ "Add Ground layers up to altitude %d, or lower top_altitude to %d."
			% [params.top_altitude, max_layer_alt]
		)


# Builds the effective TerrainGenerationParams for this regenerate call.
# Resource is deep-duplicated (subresources=true) before override application
# so we never mutate the shared `.tres` — including the inner
# `Array[TerrainBiomeBand]`, whose elements are sub-resources. A shallow
# duplicate would leave the bands shared with the .tres and any future code
# that mutates a band (e.g. weight tweak per pass) would silently mutate the
# saved asset. If no resource is assigned, falls back to default values
# (defined on TerrainGenerationParams) and warns.
func _resolve_params() -> TerrainGenerationParams:
	var p: TerrainGenerationParams
	if generation_params != null:
		p = generation_params.duplicate(true) as TerrainGenerationParams
	else:
		push_warning(
			"ProceduralWorld: no generation_params assigned — using defaults. "
			+ "Assign a .tres under res://resources/terrain/ to tune."
		)
		p = TerrainGenerationParams.new()
	if seed_override >= 0:
		p.seed = seed_override
	p.top_altitude = _ensure_even(p.top_altitude)
	return p


func clear() -> void:
	for l in ground_layers:
		if l != null:
			l.clear()
	for l in cliff_layers:
		if l != null:
			l.clear()


# ----------------------------------------------------------------------------
# Helpers
# ----------------------------------------------------------------------------

func _build_layer_map() -> Dictionary:
	var out: Dictionary = {}
	# Ground layers AND cliff layers feed the painter's `layers_by_altitude`
	# dict. Pathfinder/LayerConfigurator only see ground_layers; the cliff
	# subset is paint-only by virtue of being absent from those wirings.
	for l in ground_layers:
		_register_layer(out, l)
	for l in cliff_layers:
		_register_layer(out, l)
	return out


func _register_layer(out: Dictionary, l: TileMapLayer) -> void:
	if l == null:
		return
	if not l.has_meta("altitude"):
		push_warning(
			"ProceduralWorld: layer '%s' has no metadata/altitude — skipping in layer map."
			% l.name
		)
		return
	var alt: int = int(l.get_meta("altitude"))
	if out.has(alt):
		push_warning(
			"ProceduralWorld: two layers claim altitude %d ('%s' and '%s'); the second wins."
			% [alt, (out[alt] as TileMapLayer).name, l.name]
		)
	out[alt] = l


func _ensure_even(v: int) -> int:
	return v if v % 2 == 0 else v - 1


# Snaps the player onto the spawn cell. Reads the abstract grid directly so it works in
# both editor and runtime (Pathfinder is not @tool and its methods are placeholders
# during editor edits).
func _place_player_on_walkable(grid: TerrainGrid) -> void:
	if player == null:
		return
	var cell: Vector2i = _start_cell if _start_cell.x >= 0 else SpawnPicker.player_cell(grid)
	_start_cell = Vector2i(-1, -1)
	if cell.x < 0:
		push_warning("ProceduralWorld: no walkable cell found; leaving player at authored position.")
		return
	var world_pos: Vector2 = _cell_to_world(cell)
	# Set the ground-level (altitude-0) world position; the Player script owns
	# the altitude lift, sort-Y offset, and current_cell.
	player.global_position = world_pos
	# Drive the player's placement against the cell we just moved it to. The
	# generator is the sole placement authority on procedural maps (the player's
	# own deferred self-placement is suppressed via defer_to_external_placement
	# in _ready), so this establishes current_cell, altitude lift, sort-Y, and
	# the opening camera pan. DEFERRED so it runs after Player._ready regardless
	# of sibling _ready order (the synchronous regenerate() path can reach here
	# before the player has initialized). Editor-guarded: the non-@tool Player
	# has no runtime state during an editor Regenerate.
	if not Engine.is_editor_hint():
		# Aim the opening camera pan at the summit lake (straight-down pan start).
		# Must be set BEFORE the deferred snap_to_start, which reads it. Computed
		# here because the lake↔river distinction (water_flow) only survives in
		# the abstract grid, not the painted runtime tiles.
		player.call(&"set_opening_pan_start_cell", SpawnPicker.lake_center(grid))
		player.call_deferred(&"snap_to_start")


# Editor-safe cell→world conversion. Mirrors Pathfinder.cell_to_world: uses
# the first wired ground layer's `map_to_local` and strips its altitude lift
# so the result is in the altitude-0 frame. Avoids calling Pathfinder
# (placeholder in editor; not @tool).
func _cell_to_world(cell: Vector2i) -> Vector2:
	for layer in ground_layers:
		if layer == null:
			continue
		var p: Vector2 = layer.to_global(layer.map_to_local(cell))
		p.y -= layer.position.y
		return p
	return Vector2.ZERO
