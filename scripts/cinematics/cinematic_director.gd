class_name CinematicDirector
extends Node

## Runs a CinematicShot on scenes/cinematics/cinematic.tscn: dresses the
## mountain, freezes the clock, hides the play UI and plays the shot's beats.
##
## Command line (after `--`):
##   --shot=res://resources/cinematics/shots/<name>.tres   (else `shot` below)
##   --scout   render the whole mountain once with cell coordinates and the
##             shot's cells marked, save cinematics_out/<name>_scout.png, quit
##   --scout=x0,y0,x1,y1   same, framed on those cells, labels every 2 cells
##             with altitude (`a10`): keep a walk on one terrace
##   --once    quit after one pass (a plain run replays the shot forever)
##
## Under Movie Maker (--write-movie) it prints frame markers for the render
## script and quits after the last frame:
##   CINEMATIC_MARK start <frame>   first frame of the shot proper
##   CINEMATIC_MARK loop <frame>    first frame of the crossfade tail
##   CINEMATIC_MARK end <frame>     last frame rendered
## Frames are Engine.get_process_frames(), which the render script converts to
## movie frame indices.

const OUT_DIR: String = "res://cinematics_out"
## Frames to let the world settle after generation before the shot starts: the
## player's deferred snap, the season regrade and the camera reset all land in
## the first two.
const SETTLE_FRAMES: int = 6

@export var shot: CinematicShot

@onready var _base: Node = get_parent()

var _world: ProceduralWorld
var _player: Player
var _pathfinder: Pathfinder
var _journal: FieldJournal
## The shot's scripted animal, or null; `_animal_busy` while its beats run.
var _animal: Animal
var _animal_busy: bool = false
var _scout: bool = false
var _once: bool = false
## Every cell the shot's walks cross, planned at scatter time (start included).
var _route: Array[Vector2i] = []
## Cells the scout frames; empty = the whole mountain.
var _scout_focus: Rect2i = Rect2i()


func _enter_tree() -> void:
	# Runs before any sibling's _ready, which is where ProceduralWorld resolves
	# its params and starts generating; everything it reads is set here.
	process_mode = Node.PROCESS_MODE_ALWAYS
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--shot="):
			shot = load(arg.trim_prefix("--shot=")) as CinematicShot
		elif arg == "--scout":
			_scout = true
		elif arg == "--once":
			_once = true
		elif arg.begins_with("--scout="):
			_scout = true
			var v := arg.trim_prefix("--scout=").split_floats(",")
			if v.size() == 4:
				_scout_focus = Rect2i(int(v[0]), int(v[1]), int(v[2] - v[0]) + 1, int(v[3] - v[1]) + 1)
	if shot == null or shot.set_dressing == null:
		push_error("CinematicDirector: no shot (or shot without set_dressing).")
		return
	var s: CinematicSet = shot.set_dressing
	_world = get_parent().get_node(^"ProceduralWorld") as ProceduralWorld
	_world.generation_params = s.generation_params
	_world.seed_override = s.seed
	_world.ecosystem_override = s.ecosystem
	_world.randomize_seed_on_ready = false
	_world.show_loading_overlay = false
	_world.grid_generated.connect(s.apply_terrain)
	_world.objects_planned.connect(_on_objects_planned)
	_world.generation_finished.connect(_on_generated, CONNECT_ONE_SHOT)
	var spawner := get_parent().get_node_or_null(^"VisitorSpawner")
	if spawner != null:
		spawner.set(&"enabled", shot.visitors)
	if shot.animal != null:
		(get_parent().get_node(^"FaunaSpawner") as FaunaSpawner).enabled = false
	TranslationServer.set_locale(shot.locale)
	seed(shot.rng_seed)
	DisplayManager.force_scale(1 if _scout else shot.pixel_scale)


func _on_objects_planned(grid: TerrainGrid, spawn_ctx: Dictionary) -> void:
	shot.set_dressing.apply(grid, spawn_ctx)
	if shot.clear_walk_route:
		_clear_route(grid, spawn_ctx)


# Empty every cell the shot's walks will cross. Plants and the player share a
# cell's sort position and the depth fights; rocks would block the route.
#
# Planned here, before anything spawns, on the graph ProceduralWorld already
# rebuilt: rocks are not occupants yet and plants only add walk cost, so once
# the route's cells are emptied the real find_path at play time returns this
# same route (everything else got costlier, nothing on it did).
func _clear_route(grid: TerrainGrid, spawn_ctx: Dictionary) -> void:
	var pf: Pathfinder = _world.pathfinder
	var mature: Dictionary = spawn_ctx.get("mature", {})
	# The ladders are built after spawning, but their climb is only a traversal
	# edge to the router: lend the edges for planning, then take them back so
	# Ladder.build adds them for real.
	for foot: Vector2i in shot.ladders:
		pf.add_traversal_edge(foot, shot.ladders[foot])
	var cells := _planned_route(pf)
	for foot: Vector2i in shot.ladders:
		pf.remove_traversal_edge(foot, shot.ladders[foot])
		cells.append(foot)
		cells.append(shot.ladders[foot])
	_route = cells
	for cell: Vector2i in cells:
		var c: TerrainCell = grid.at_or_null(cell.x, cell.y)
		if c == null or c.object_kind == &"":
			continue
		if shot.set_dressing.placements.has(cell):
			push_warning("CinematicDirector: placement %s (%s) is on the walk route; removed."
					% [cell, shot.set_dressing.placements[cell]])
		c.object_kind = &""
		mature.erase(cell)


# Start cell plus every cell of every WALK_TO leg, as `pf` routes them now.
func _planned_route(pf: Pathfinder) -> Array[Vector2i]:
	var at: Vector2i = shot.start_cell
	var cells: Array[Vector2i] = [at]
	for beat: CinematicBeat in shot.beats:
		if beat.kind != CinematicBeat.Kind.WALK_TO:
			continue
		var path := pf.find_path(at, beat.cell)
		if path.is_empty() and at != beat.cell:
			push_error("CinematicDirector: no route %s -> %s." % [at, beat.cell])
			continue
		cells.append_array(path)
		at = beat.cell
	return cells


# The shot's ladders, as TraversalPlacementController builds one minus the
# price and the spawn flash: they are part of the set.
func _build_ladders() -> void:
	if shot.ladders.is_empty():
		return
	var tpc := _base.get_node(^"TraversalPlacementController") as TraversalPlacementController
	var placer := StructurePlacer.new(tpc.structure_layer_manager)
	var blueprint := LadderBlueprint.new()
	for foot: Vector2i in shot.ladders:
		var top: Vector2i = shot.ladders[foot]
		var site := PlacementSite.new(_pathfinder, foot)
		var verdict := blueprint.verdict(site, top)
		if verdict != TraversalBlueprint.OK:
			push_error("CinematicDirector: ladder %s -> %s rejected: %s." % [foot, top, verdict])
			continue
		for ladder in blueprint.structures(site, top, placer):
			tpc.world.add_child(ladder)
			if not ladder.build():
				push_error("CinematicDirector: ladder %s -> %s failed to build." % [foot, top])
				ladder.queue_free()


# After spawning: every cell the walks were planned through must still be
# empty, and each planned leg must still be the route find_path returns.
func _check_route() -> void:
	var grid := _pathfinder.grid()
	var busy: Array[Vector2i] = []
	for cell: Vector2i in _route:
		var occ: Node2D = grid.occupant_at(cell) if grid != null else null
		if occ != null and not occ is Traversal:
			busy.append(cell)
	if not busy.is_empty():
		push_warning("CinematicDirector: occupants on the walk route at %s." % [busy])
	var walked := _planned_route(_pathfinder)
	for foot: Vector2i in shot.ladders:
		walked.append(foot)
		walked.append(shot.ladders[foot])
	if shot.clear_walk_route and walked != _route:
		push_warning("CinematicDirector: the walk route changed after spawning; cleared cells are not the walked ones.")
	print("CinematicDirector: route %d cells, %d with occupants." % [_route.size(), busy.size()])


func _on_generated() -> void:
	for _i in SETTLE_FRAMES:
		await get_tree().process_frame
	_player = get_tree().get_first_node_in_group(&"player") as Player
	_pathfinder = get_tree().get_first_node_in_group(Pathfinder.GROUP_NAME) as Pathfinder
	_journal = get_tree().get_first_node_in_group(&"journal") as FieldJournal
	_stage_world()
	_build_ladders()
	_check_route()
	_spawn_animal()
	if _scout:
		await _render_scout()
		get_tree().quit()
		return
	await _stage_player()
	# Movie Maker and --once render the shot a single time and quit; a plain
	# run (previewing in a window) replays it until closed. Replays see the
	# plant already identified, so they get the "known" line and the weak flash.
	while true:
		await _play_once()
		if _once or not Engine.get_write_movie_path().is_empty():
			get_tree().quit()
			return
		await _stage_player()


# Teleport twice: the first reset_smoothing runs against the camera's stale
# transform and the view still eases for a few frames. Then wait out the
# lantern fade and anything else still moving, so the shot opens on a still
# frame (the pre-start frames are cut by the render script).
func _stage_player() -> void:
	if _animal != null:
		_animal.place_at(shot.animal_start_cell)
		_animal.face(shot.animal_start_facing)
	_player.teleport(shot.start_cell, shot.start_facing)
	await get_tree().process_frame
	await get_tree().process_frame
	_player.teleport(shot.start_cell, shot.start_facing)
	await _settle_camera(1.0)


## Wait until the view has stopped moving (3 frames under 0.05 px) and at least
## `min_seconds` have passed. Capped at 5 s so a camera that never settles
## costs a warning, not a hung render.
func _settle_camera(min_seconds: float) -> void:
	var cam := get_viewport().get_camera_2d()
	if cam == null:
		return
	var last := cam.get_screen_center_position()
	var still: int = 0
	var t: float = 0.0
	while t < min_seconds or still < 3:
		await get_tree().process_frame
		t += get_process_delta_time()
		var p := cam.get_screen_center_position()
		still = still + 1 if p.distance_to(last) < 0.05 else 0
		last = p
		if t > 5.0:
			push_warning("CinematicDirector: camera still moving after 5 s.")
			return


func _play_once() -> void:
	_mark(&"start")
	_edge_frames = 0
	_edge_first = -1
	_watching_edges = true
	_run_animal()   # not awaited: it plays beside the player's beats
	for beat: CinematicBeat in shot.beats:
		await _run(beat)
		print("CinematicDirector: %s done at frame %d, player %s facing %d" % [
			CinematicBeat.Kind.keys()[beat.kind], Engine.get_process_frames(),
			_player.current_cell, _player.facing()])
	if _player.current_cell != shot.start_cell or _player.facing() != shot.start_facing:
		push_warning("CinematicDirector: shot ends on %s facing %d, starts on %s facing %d; it will not loop."
				% [_player.current_cell, _player.facing(), shot.start_cell, shot.start_facing])
	# The follow camera trails the last step; a crossfade over a moving view
	# would ghost the whole frame, so the loop point waits for it to land.
	await _settle_camera(0.0)
	while _animal_busy:
		await get_tree().process_frame
	_mark(&"loop")
	await _hold(shot.crossfade_seconds)
	_mark(&"end")
	_watching_edges = false
	if _edge_frames > 0:
		push_warning("CinematicDirector: background visible in %d frames (first at frame %d); move the route away from the map edge."
				% [_edge_frames, _edge_first])
	print("CinematicDirector: edge check, %d frames off the map." % _edge_frames)


# --- Map-edge check -------------------------------------------------------------
#
# The view must stay over terrain: past the disc's edge only the background
# colour draws. Each frame of the shot, the view's corners and edge midpoints
# are tested against the painted columns: a point is covered when some cell's
# column (its top at visual_top half-steps, its walls down to altitude 0)
# projects onto it. Approximate (whole half-steps, no partial tiles), which is
# the right side to err on for a framing check.

var _watching_edges: bool = false
var _edge_frames: int = 0
var _edge_first: int = -1


func _process(_delta: float) -> void:
	if not _watching_edges:
		return
	var inv := get_viewport().get_canvas_transform().affine_inverse()
	var r := get_viewport().get_visible_rect()
	var pts: Array[Vector2] = []
	for fx: float in [0.0, 0.5, 1.0]:
		for fy: float in [0.0, 0.5, 1.0]:
			if fx == 0.5 and fy == 0.5:
				continue
			pts.append(inv * (r.position + r.size * Vector2(fx, fy)))
	for p: Vector2 in pts:
		if not _covered(p):
			_edge_frames += 1
			if _edge_first < 0:
				_edge_first = Engine.get_process_frames()
			return


func _covered(p: Vector2) -> bool:
	var grid := _pathfinder.grid()
	if grid == null:
		return true
	for hs in range(0, 34, 2):
		var cell := _pathfinder.world_to_cell(p + Vector2(0.0, hs * Pathfinder.HALF_STEP_PX))
		var t := grid.get_tile(cell)
		if t != null and t.visual_top >= hs:
			return true
	return false


# Freeze the clock at the shot's hour, pin the weather and the season look, and
# take every piece of play UI off the screen.
func _stage_world() -> void:
	# Frozen by time_scale, NOT paused: DayNightSceneController skips its weather
	# step while TimeManager.paused, so the rain override below would never land
	# and whatever the boot roll rained would stay on screen.
	# Again here, after every _ready: LocaleManager / TitleIntro apply the
	# default locale after _enter_tree, which left es_CO shots in English.
	TranslationServer.set_locale(shot.locale)
	TimeManager.paused = false
	TimeManager.time_scale = 0.0
	TimeManager.set_time(shot.time_of_day)
	var dn := get_tree().get_first_node_in_group(DayNightSceneController.GROUP) as DayNightSceneController
	if dn != null:
		if shot.season != null:
			dn.set_profile(shot.season.day_night_profile)
		dn.set_rain_override(shot.rain)
		# The controller writes wind_intensity only when the clock moves, and the
		# clock is frozen, so this holds for the whole shot.
		if shot.wind >= 0.0:
			for mat: ShaderMaterial in dn.wind_materials:
				mat.set_shader_parameter(&"wind_intensity", shot.wind)
	for path: NodePath in [^"HUD", ^"UXOverlay", ^"PauseMenu"]:
		var n := _base.get_node_or_null(path)
		if n != null and "visible" in n:
			n.set(&"visible", false)
	var cam := _player.get_node_or_null(^"Camera2D") as Camera2D
	if cam != null and shot.camera_follow_speed > 0.0:
		cam.position_smoothing_speed = shot.camera_follow_speed
	# The player wears the grass it walks on, and worn grass is a tile swap
	# that would differ between the loop's first and last frame.
	var codex := get_tree().get_first_node_in_group(SpeciesCodex.GROUP)
	if codex != null:
		for id: StringName in shot.known_species:
			codex.call(&"discover", id)
	var regrowth := get_tree().get_first_node_in_group(&"regrowth")
	if regrowth != null:
		regrowth.set(&"player_trample_fraction", 0.0)
	var ctm := _base.get_node_or_null(^"ClickToMoveController")
	if ctm != null:
		ctm.set(&"enabled", false)


func _run(beat: CinematicBeat) -> void:
	match beat.kind:
		CinematicBeat.Kind.WALK_TO:
			await _walk_to(beat.cell)
		CinematicBeat.Kind.WAIT:
			await _hold(beat.seconds)
			return
		CinematicBeat.Kind.FACE:
			_player.face(beat.facing)
		CinematicBeat.Kind.INSPECT:
			_inspect(beat.cell)
		CinematicBeat.Kind.OPEN_JOURNAL:
			if beat.species != &"" and not _journal.show_species(beat.species):
				push_warning("CinematicDirector: '%s' is not identified; opening the run spread." % beat.species)
			_journal.open()
		CinematicBeat.Kind.CLOSE_JOURNAL:
			_journal.close()
			while get_tree().paused:
				await get_tree().process_frame
		CinematicBeat.Kind.SNAPSHOT:
			await RenderingServer.frame_post_draw
			DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
			var suffix := "" if beat.species == &"" else "_" + String(beat.species)
			var out := "%s/%s%s.png" % [OUT_DIR, shot.name, suffix]
			get_viewport().get_texture().get_image().save_png(out)
			print("CinematicDirector: snapshot %s" % ProjectSettings.globalize_path(out))
	await _hold(beat.seconds)


func _walk_to(cell: Vector2i) -> void:
	var path: Array[Vector2i] = _pathfinder.find_path(_player.current_cell, cell)
	if path.size() < 2:
		if _player.current_cell != cell:
			push_error("CinematicDirector: no path %s -> %s." % [_player.current_cell, cell])
		return
	path.remove_at(0)
	_player.follow_path(path)
	await _player.arrived


# --- Scripted animal ------------------------------------------------------------

# FaunaSpawner.spawn_plan for one animal, minus its brain: nothing calls
# Animal.tick, so it neither wanders, hides from the hour and the rain, nor
# flees. Its own _process moves it along the paths the beats give it.
func _spawn_animal() -> void:
	if shot.animal == null:
		return
	if not _pathfinder.is_walkable(shot.animal_start_cell):
		push_error("CinematicDirector: the animal cannot stand on %s." % shot.animal_start_cell)
		return
	_animal = shot.animal.scene.instantiate() as Animal
	_player.get_parent().add_child(_animal)
	var stream := RandomNumberGenerator.new()
	stream.seed = shot.rng_seed
	_animal.setup(shot.animal, _pathfinder, stream, shot.animal_start_cell)
	_animal.set_process(true)


func _run_animal() -> void:
	if _animal == null:
		return
	_animal_busy = true
	var base_fps: float = _animal.walk_fps
	for beat: CinematicBeat in shot.animal_beats:
		match beat.kind:
			CinematicBeat.Kind.WALK_TO:
				_animal.walk_fps = base_fps * (shot.animal.flee_fps_scale if beat.flee else 1.0)
				var path := _pathfinder.find_path(_animal.current_cell, beat.cell)
				if path.size() < 2:
					push_error("CinematicDirector: no animal path %s -> %s." % [_animal.current_cell, beat.cell])
					continue
				path.remove_at(0)
				_animal.follow_path(path)
				while _animal.is_moving():
					await get_tree().process_frame
			CinematicBeat.Kind.FACE:
				_animal.face(beat.facing)
			CinematicBeat.Kind.WAIT:
				pass
			_:
				push_warning("CinematicDirector: %s is not an animal beat." % CinematicBeat.Kind.keys()[beat.kind])
		await _hold(beat.seconds)
		print("CinematicDirector: animal %s done at frame %d on %s facing %d, player on %s" % [
			CinematicBeat.Kind.keys()[beat.kind], Engine.get_process_frames(),
			_animal.current_cell, _animal.facing(), _player.current_cell])
	_animal.walk_fps = base_fps
	if _animal.current_cell != shot.animal_start_cell or _animal.facing() != shot.animal_start_facing:
		push_warning("CinematicDirector: the animal ends on %s facing %d, starts on %s facing %d; it will not loop."
				% [_animal.current_cell, _animal.facing(), shot.animal_start_cell, shot.animal_start_facing])
	_animal_busy = false


# The inspect verb as TileInteractionController runs it, minus the menu: the
# codex entry, the camera flash, the toast and the voice.
func _inspect(cell: Vector2i) -> void:
	var tic := get_tree().get_first_node_in_group(TileInteractionController.GROUP_NAME) as TileInteractionController
	var ctx := ActionContext.new()
	ctx.cell = cell
	ctx.tile = _pathfinder.get_tile(cell)
	ctx.player_cell = _player.current_cell
	ctx.player = _player
	ctx.tile_interaction = tic
	ctx.pathfinder = _pathfinder
	ctx.codex = get_tree().get_first_node_in_group(SpeciesCodex.GROUP)
	ctx.opens_journal = false
	var action := ActionInspect.new()
	if action.species_at(ctx) == &"":
		push_warning("CinematicDirector: nothing to inspect on %s." % cell)
		return
	action.execute(ctx)


# A timer that runs through the pause the open journal holds.
func _hold(seconds: float) -> void:
	if seconds > 0.0:
		await get_tree().create_timer(seconds, true).timeout


func _mark(what: StringName) -> void:
	print("CINEMATIC_MARK %s %d" % [what, Engine.get_process_frames()])


# --- Scout render --------------------------------------------------------------

func _render_scout() -> void:
	# One window pixel per world pixel (force_scale(1) in _enter_tree): the
	# coordinate labels need the room the 4x game scale does not leave.
	# Midday whatever the shot's hour, so a night shot's cells can be read.
	TimeManager.set_time(0.45)
	var win := get_window()
	var params: TerrainGenerationParams = shot.set_dressing.generation_params
	var overlay := _ScoutOverlay.new()
	overlay.pathfinder = _pathfinder
	overlay.size_cells = Vector2i(params.width, params.height)
	overlay.shot = shot
	overlay.focus = _scout_focus
	_player.get_parent().add_child(overlay)
	var bounds := overlay.world_bounds()
	var cam := Camera2D.new()
	_player.get_parent().add_child(cam)
	cam.global_position = bounds.get_center()
	var z: float = minf(float(win.size.x) / bounds.size.x, float(win.size.y) / bounds.size.y)
	cam.zoom = Vector2(z, z)
	cam.make_current()
	for _i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var out := "%s/%s_scout.png" % [OUT_DIR, shot.name]
	get_viewport().get_texture().get_image().save_png(out)
	print("CinematicDirector: scout written to %s" % ProjectSettings.globalize_path(out))


## Cell coordinates every SPACING cells, plus the shot's cells: start (white
## ring), walk targets (gold), inspect targets (red), placements (green).
class _ScoutOverlay extends Node2D:
	var pathfinder: Pathfinder
	var size_cells: Vector2i
	var shot: CinematicShot
	var focus: Rect2i

	func _ready() -> void:
		z_index = 4000
		z_as_relative = false
		top_level = true

	func surface(cell: Vector2i) -> Vector2:
		return pathfinder.cell_visual_center(cell)

	func _area() -> Rect2i:
		return focus if focus.has_area() else Rect2i(Vector2i.ZERO, size_cells)

	func world_bounds() -> Rect2:
		var a := _area()
		var r := Rect2(surface(a.position), Vector2.ZERO)
		for y in range(a.position.y, a.end.y):
			for x in range(a.position.x, a.end.x):
				r = r.expand(surface(Vector2i(x, y)))
				r = r.expand(pathfinder.cell_to_world(Vector2i(x, y)))
		return r.grow(24.0)

	func _draw() -> void:
		var a := _area()
		var spacing: int = 4
		if focus.has_area():
			spacing = 1 if focus.size.x * focus.size.y <= 100 else 2
		for y in range(a.position.y - a.position.y % spacing, a.end.y, spacing):
			for x in range(a.position.x - a.position.x % spacing, a.end.x, spacing):
				var c := Vector2i(x, y)
				if not pathfinder.is_terrain_walkable(c):
					continue
				var p := surface(c)
				draw_rect(Rect2(p - Vector2(1, 1), Vector2(2, 2)), Palette.at(23))
				var text := "%d,%d" % [x, y]
				if focus.has_area():
					text += " a%d" % int(pathfinder.altitude_center(c))
				_label(p + Vector2(2, -2), text, Palette.at(23))
		for cell: Vector2i in shot.set_dressing.placements:
			_ring(cell, Palette.at(22), "%s" % shot.set_dressing.placements[cell])
		for b: CinematicBeat in shot.beats:
			if b.kind == CinematicBeat.Kind.WALK_TO:
				_ring(b.cell, Palette.ACCENT, "%d,%d" % [b.cell.x, b.cell.y])
			elif b.kind == CinematicBeat.Kind.INSPECT:
				_ring(b.cell, Palette.at(5), "inspect")
		for foot: Vector2i in shot.ladders:
			var top: Vector2i = shot.ladders[foot]
			draw_line(surface(foot), surface(top), Palette.at(27), 2.0)
			_ring(foot, Palette.at(27), "ladder")
		_ring(shot.start_cell, Palette.at(23), "start")

	func _ring(cell: Vector2i, color: Color, label: String) -> void:
		var p := surface(cell)
		draw_arc(p, 6.0, 0.0, TAU, 16, color, 1.5)
		_label(p + Vector2(7, 4), label, color)

	# Dark drop shadow so a label reads on snow and on grass alike.
	func _label(p: Vector2, text: String, color: Color) -> void:
		var font := ThemeDB.fallback_font
		draw_string(font, p + Vector2(1, 1), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Palette.at(30))
		draw_string(font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, color)
