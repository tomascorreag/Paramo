@tool
extends SceneTree

# ============================================================================
# balance_sim.gd — headless Monte Carlo balance simulator (CLI entry point).
# ============================================================================
#
# Runs N complete, deterministic game runs against the real simulation stack
# (SimWorld + SimRunner — the same advance/tick/sim_tick functions a game
# frame calls) and writes CSV for external analysis (pandas). Column docs
# live in sim_runner.gd's header; scenarios in sim_scenarios.gd.
#
#   # 100 runs of the default balance, CSVs into sim_out/:
#   Godot --path . --headless --script res://scripts/tools/sim/balance_sim.gd -- --runs 100
#   # a scenario, custom seed range, per-day rows too:
#   ... -- --runs 500 --seed0 1000 --scenario fast_regrowth --per-day --out sim_out/fast
#   # one knob without a scenario (any exported var on a system node or autoload):
#   ... -- --scenario no_bot --set RegrowthManager.base_recovery_per_day=0.2
#   # trace rows every 4 ticks for design/paramo_sim.xmile (run_xmile.py --sim):
#   ... -- --scenario no_bot --per-day --trace 4 --out sim_out/xm_fit
#   # parity check: is a sim seed the same mountain level1 builds at that seed?
#   ... -- --verify-paint
#   # the pre-2026-12-22 terrain, to reproduce an older number:
#   ... -- --map legacy
#
# Runs are on level1's terrain and ecosystem (ShippingMap) unless --map says otherwise.
#
# Sharding: runs are seeded seed0..seed0+runs-1, so several OS processes with
# disjoint --seed0 ranges are embarrassingly parallel; concat the CSVs.
#
# Two hard-won structural rules (see the tool-script-autoload-timing memory):
#  - ALL work happens in _process (first call), never _init — autoload global
#    identifiers aren't registered with the GDScript compiler during SceneTree
#    construction, so load() of any system script would fail there.
#  - Scripts that reference autoload identifiers at compile time (SimRunner,
#    SimWeatherHost, the system scripts) are load()ed at runtime, NEVER named
#    as compile-time identifiers here.
# ============================================================================

const DEFAULT_OUT: String = "sim_out"

const _AUTOLOADS: Array = [
	["DisplayManager", "res://scripts/systems/display_manager.gd"],
	["TimeManager", "res://scripts/systems/time_manager.gd"],
	["Debug", "res://scripts/systems/debug.gd"],
	["FireManager", "res://scripts/systems/fire_manager.gd"],
	["ResourceLedger", "res://scripts/systems/resource_ledger.gd"],
	["SeasonManager", "res://scripts/systems/season_manager.gd"],
]

var _ran: bool = false


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true
	var code: int = _run()
	quit(code)
	return true


func _run() -> int:
	var runs: int = 10
	var seed0: int = 1
	var scenario_name: String = "defaults"
	var map: String = SimScenarios.MAP_LEVEL1
	var out_dir: String = DEFAULT_OUT
	var per_day: bool = false
	# --trace N: one row every N ticks (4 = one real second = 1/240 day) into
	# trace.csv, for the XMILE model's rain driver and fit.
	var trace_stride: int = 0
	var sets: Dictionary = {}  # --set Node.prop=value
	var fire_salt: int = 0
	var bot_sets: Dictionary = {}  # --bot prop=value
	var quiet: bool = false
	var verify_paint: bool = false
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var i: int = 0
	while i < args.size():
		match args[i]:
			"--runs", "--seeds":
				i += 1
				runs = maxi(1, int(args[i]))
			"--seed0":
				i += 1
				seed0 = int(args[i])
			"--scenario":
				i += 1
				scenario_name = args[i]
			"--map":
				i += 1
				map = args[i]
			"--out":
				i += 1
				out_dir = args[i]
			"--per-day":
				per_day = true
			"--trace":
				i += 1
				trace_stride = maxi(1, int(args[i]))
			"--bot":
				# prop=value on the bot's BotPolicy (see bot_policy.gd).
				i += 1
				var bkv: PackedStringArray = args[i].split("=", true, 1)
				if bkv.size() != 2:
					push_error("balance_sim: --bot wants prop=value, got '%s'" % args[i])
					return 1
				bot_sets[bkv[0]] = str_to_var(bkv[1]) if bkv[1].is_valid_float() \
						or bkv[1] in ["true", "false"] else bkv[1]
			"--fire-salt":
				# Same weather/terrain/crowd per seed, different fire RNG.
				i += 1
				fire_salt = int(args[i])
			"--set":
				# Node.prop=value, merged into the scenario's balance overrides,
				# so one knob can be tried without writing a scenario.
				i += 1
				var kv: PackedStringArray = args[i].split("=", true, 1)
				var np: PackedStringArray = kv[0].split(".", true, 1)
				if kv.size() != 2 or np.size() != 2:
					push_error("balance_sim: --set wants Node.prop=value, got '%s'" % args[i])
					return 1
				if not sets.has(np[0]):
					sets[np[0]] = {}
				sets[np[0]][np[1]] = str_to_var(kv[1]) if kv[1].is_valid_float() \
						or kv[1] in ["true", "false"] else kv[1]
			"--quiet":
				quiet = true
			"--verify-paint":
				verify_paint = true
			_:
				push_warning("balance_sim: unknown arg '%s'" % args[i])
		i += 1

	_install_autoloads()

	if verify_paint:
		return _verify_paint(mini(runs, 3))

	if not SimScenarios.SCENARIOS.has(scenario_name):
		push_error("balance_sim: unknown scenario '%s'. Known: %s"
				% [scenario_name, SimScenarios.SCENARIOS.keys()])
		return 1
	if map not in SimScenarios.MAPS:
		push_error("balance_sim: unknown map '%s'. Known: %s" % [map, SimScenarios.MAPS])
		return 1
	var scenario: Dictionary = SimScenarios.get_scenario(scenario_name)
	scenario["map"] = map
	if fire_salt != 0:
		scenario["fire_seed_salt"] = fire_salt
	if not bot_sets.is_empty():
		var bot_cfg: Dictionary = scenario.get("bot", {})
		bot_cfg.merge(bot_sets, true)
		scenario["bot"] = bot_cfg
		print("bot overrides: %s" % bot_cfg)
	if not sets.is_empty():
		var balance: Dictionary = scenario.get("balance", {})
		for node_name: String in sets:
			if not balance.has(node_name):
				balance[node_name] = {}
			for prop: String in sets[node_name]:
				balance[node_name][prop] = sets[node_name][prop]
		scenario["balance"] = balance
		print("balance overrides: %s" % balance)

	var world: SimWorld = SimWorld.new()
	world.name = "SimWorld"
	root.add_child(world)
	var runner: Node = Node.new()
	runner.set_script(load("res://scripts/tools/sim/sim_runner.gd"))
	runner.name = "SimRunner"
	root.add_child(runner)
	runner.set(&"world", world)

	var run_columns: PackedStringArray = runner.get(&"RUN_COLUMNS")
	var day_columns: PackedStringArray = runner.get(&"DAY_COLUMNS")
	var run_rows: Array = []
	var day_rows: Array = []
	var trace_rows: Array = []
	var t_all: int = Time.get_ticks_usec()

	for r in runs:
		var run_seed: int = seed0 + r
		var t0: int = Time.get_ticks_usec()
		var result: Dictionary = runner.call(&"run_one", run_seed, scenario, per_day,
				trace_stride)
		trace_rows.append_array(result.get("trace", []))
		var ms: float = (Time.get_ticks_usec() - t0) / 1000.0
		var row: Dictionary = result["run"]
		row["sim_ms"] = "%.0f" % ms
		run_rows.append(row)
		day_rows.append_array(result["days"])
		if not quiet:
			print("seed %d: days=%d grass_end=%.2f tokens=%.0f charred=%d  (%.0f ms)" % [
					run_seed, int(row["days"]), float(row["grass_frac_end"]),
					float(row["tokens_final"]), int(row["charred_end"]), ms])

	var total_s: float = (Time.get_ticks_usec() - t_all) / 1_000_000.0

	# --- CSV out -------------------------------------------------------------
	var out_abs: String = _resolve_out_dir(out_dir)
	var err: int = DirAccess.make_dir_recursive_absolute(out_abs)
	if err != OK and err != ERR_ALREADY_EXISTS:
		push_error("balance_sim: cannot create out dir %s (err %d)" % [out_abs, err])
		return 1
	var columns_with_ms: PackedStringArray = run_columns.duplicate()
	columns_with_ms.append("sim_ms")
	_write_csv(out_abs.path_join("runs.csv"), columns_with_ms, run_rows)
	if per_day:
		_write_csv(out_abs.path_join("days.csv"), day_columns, day_rows)
	if trace_stride > 0:
		_write_csv(out_abs.path_join("trace.csv"),
				runner.get(&"TRACE_COLUMNS"), trace_rows)
		print("csv: %s" % out_abs.path_join("trace.csv"))

	_print_summary("%s on %s" % [scenario_name, map], run_rows, total_s, out_abs, per_day)
	return 0


# --- summary -----------------------------------------------------------------

func _print_summary(title: String, rows: Array, total_s: float,
		out_abs: String, per_day: bool) -> void:
	print("")
	print("=== %s: %d run(s) in %.1f s (%.1f runs/min) ===" % [
			title, rows.size(), total_s,
			60.0 * rows.size() / maxf(total_s, 0.001)])
	for col in ["grass_frac_end", "grass_frac_min", "appeal_min", "rain_frac",
			"dryness_mean", "tokens_final", "water_final", "charred_end",
			"fires_ignited", "peak_fires"]:
		var vals: Array = []
		for row: Dictionary in rows:
			vals.append(float(row[col]))
		print("  %-16s mean %8.2f  sd %7.2f  min %8.2f  max %8.2f" % [
				col, _mean(vals), _sd(vals), vals.min(), vals.max()])
	print("csv: %s" % out_abs.path_join("runs.csv"))
	if per_day:
		print("csv: %s" % out_abs.path_join("days.csv"))


static func _mean(vals: Array) -> float:
	var s: float = 0.0
	for v in vals:
		s += v
	return s / maxi(vals.size(), 1)


static func _sd(vals: Array) -> float:
	if vals.size() < 2:
		return 0.0
	var m: float = _mean(vals)
	var acc: float = 0.0
	for v in vals:
		acc += (v - m) * (v - m)
	return sqrt(acc / (vals.size() - 1))


# --- CSV ---------------------------------------------------------------------

func _resolve_out_dir(out_dir: String) -> String:
	if out_dir.is_absolute_path() or out_dir.begins_with("user://"):
		return ProjectSettings.globalize_path(out_dir)
	return ProjectSettings.globalize_path("res://").path_join(out_dir)


func _write_csv(path: String, columns: PackedStringArray, rows: Array) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("balance_sim: cannot write %s (err %d)"
				% [path, FileAccess.get_open_error()])
		return
	f.store_line(",".join(columns))
	for row: Dictionary in rows:
		var cells: PackedStringArray = []
		for col in columns:
			cells.append(str(row.get(col, "")))
		f.store_line(",".join(cells))
	f.close()


# --- parity: SimWorld vs level1's own ProceduralWorld ------------------------

# The two sides get their terrain and ecosystem separately, the game's from
# level1.tscn and the sim's from ShippingMap, so this also fails if the sim is
# pointed at a different mountain. Taking the sim's params from the scene hid
# exactly that until 2026-12-22.
func _verify_paint(seeds: int) -> int:
	var packed: PackedScene = load(ShippingMap.SCENE)
	if packed == null:
		push_error("balance_sim: cannot load %s" % ShippingMap.SCENE)
		return 1
	# Deliberately NOT added to the tree: a tile census needs no _ready side
	# effects, and out-of-tree the spawned occupants can't crash on
	# get_tree() or register grid claims that would outlive the check.
	var scene_root: Node = packed.instantiate(PackedScene.GEN_EDIT_STATE_MAIN)
	var pw: Node = _find_by_script(scene_root, "procedural_world.gd")
	if pw == null:
		push_error("balance_sim: no ProceduralWorld in %s" % ShippingMap.SCENE)
		scene_root.free()
		return 1
	# The game keeps no reference to its TerrainGrid; it hands it out while building.
	var game_grid: Array[TerrainGrid] = [null]
	pw.connect(&"grid_generated", func(g: TerrainGrid) -> void: game_grid[0] = g)

	var world: SimWorld = SimWorld.new()
	world.name = "SimWorldParity"
	root.add_child(world)

	var saved_seed_override: Variant = pw.get(&"seed_override")
	var failures: int = 0
	for s in seeds:
		var run_seed: int = 1000 + s
		pw.set(&"seed_override", run_seed)
		pw.call(&"regenerate")
		var params := SimScenarios.terrain(SimScenarios.MAP_LEVEL1, run_seed)
		var game_layers: Array = pw.get(&"ground_layers")
		# SimWorld hard-codes the layer stack that mirrors procedural_base.tscn;
		# if the scene grows or shrinks its stack the comparison below would
		# silently truncate — fail loudly instead.
		if game_layers.size() != world.ground_layers.size():
			push_error(
					"balance_sim: ground layer stack mismatch (game %d vs sim %d) — update SimWorld's GROUND_TOP_ALTITUDE stack"
					% [game_layers.size(), world.ground_layers.size()])
			failures += 1
			break
		# Cell-for-cell: [altitude, source, atlas coord] per cell, so a variant
		# swap or one-layer shift fails instead of netting out in a histogram.
		var game_map: Dictionary = SimWorld.cell_map_of(
				game_layers, params.width, params.height)

		world.regenerate(params, SimScenarios.ecosystem(SimScenarios.MAP_LEVEL1))
		var sim_map: Dictionary = world.cell_map()
		var game_objects: Dictionary = _object_map(game_grid[0])
		var sim_objects: Dictionary = _object_map(world.grid)

		if sim_map == game_map and sim_objects == game_objects:
			print("seed %d: parity OK — %d cells and %d objects identical, %s, census %s" % [
					run_seed, sim_map.size(), sim_objects.size(),
					world.grid.ecosystem.id, world.cell_census()])
		elif sim_map == game_map:
			failures += 1
			print("seed %d: OBJECT MISMATCH — game %d (%s) vs sim %d (%s)" % [
					run_seed, game_objects.size(), game_grid[0].ecosystem.id,
					sim_objects.size(), world.grid.ecosystem.id])
		else:
			failures += 1
			var diffs: Array = []
			for key: Vector3i in game_map:
				if sim_map.get(key) != game_map[key]:
					diffs.append(key)
			for key: Vector3i in sim_map:
				if not game_map.has(key):
					diffs.append(key)
			print("seed %d: PARITY MISMATCH — %d differing cell(s), e.g. %s" % [
					run_seed, diffs.size(), diffs.slice(0, 5)])

	pw.set(&"seed_override", saved_seed_override)
	scene_root.free()
	world.free()
	print("--- paint parity: %s ---" % ("PASS" if failures == 0 else "FAIL"))
	return 0 if failures == 0 else 1


# Every plant and rock the grid holds: cell -> kind.
func _object_map(grid: TerrainGrid) -> Dictionary:
	var out: Dictionary = {}
	for y in grid.height:
		for x in grid.width:
			var kind: StringName = grid.at(x, y).object_kind
			if kind != &"":
				out[Vector2i(x, y)] = kind
	return out


func _find_by_script(node: Node, script_name: String) -> Node:
	var scr := node.get_script() as Script
	if scr != null and scr.resource_path.ends_with(script_name):
		return node
	for child in node.get_children():
		var found := _find_by_script(child, script_name)
		if found != null:
			return found
	return null


func _install_autoloads() -> void:
	for entry in _AUTOLOADS:
		if root.has_node(NodePath(entry[0])):
			continue
		var scr := load(entry[1]) as Script
		if scr == null:
			push_error("balance_sim: missing autoload script %s" % entry[1])
			continue
		var node := Node.new()
		node.set_script(scr)
		node.name = entry[0]
		root.add_child(node)
