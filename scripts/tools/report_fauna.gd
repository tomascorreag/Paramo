@tool
extends SceneTree

# ============================================================================
# report_fauna.gd — CLI tool
# ============================================================================
#
# Per ecosystem × species: how many animals a real generated map gets, at what
# altitudes, on what ground, and how many homes sit in frailejón cover. Uses the
# same generation and object scatter as report_flora_scatter.gd, then
# FaunaSpawner.plan_homes. Run after retuning resources/fauna/*.tres.
#
#   godot --headless --script res://scripts/tools/report_fauna.gd -- --seeds 12
#
# ============================================================================

const _HARNESS = preload("res://scripts/tools/verify_terrain_invariants.gd")


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var seeds: int = 12
	var i := 0
	while i < args.size():
		if args[i] == "--seeds" and i + 1 < args.size():
			seeds = int(args[i + 1])
			i += 1
		i += 1
	var overrides: Dictionary = {}
	for scen in _HARNESS.SCENARIOS:
		if scen["name"] == "level1":
			overrides = scen["overrides"]
	var species: Array[AnimalSpeciesData] = []
	species.assign(FaunaSpawner.new().species)
	print("report_fauna — level1, %d seeds" % seeds)
	for profile in ObjectPainter.profiles():
		for data in species:
			var counts := PackedInt32Array()
			var expected_sum: float = 0.0
			var alts := PackedInt32Array()
			var by_biome: Dictionary = {}
			var sheltered: int = 0
			for s in seeds:
				var params := _HARNESS._make_params(overrides)
				params.seed = s
				var grid: TerrainGrid = TerrainGenerator.generate(params)
				var rng := RandomNumberGenerator.new()
				rng.seed = s ^ ObjectPainter.OBJECT_SEED_XOR
				ObjectPainter.assign_object_kinds(grid, rng, profile)
				var suit := FaunaSpawner.suitability_map(grid, data)
				expected_sum += FaunaSpawner.expected_count(data, suit,
						profile.fauna_scale_for(data.id))
				var frng := RandomNumberGenerator.new()
				frng.seed = s ^ FaunaSpawner.SEED_XOR_FAUNA
				var only: Array[AnimalSpeciesData] = [data]
				var homes := FaunaSpawner.plan_homes(grid, only, frng)
				counts.append(homes.size())
				for h: Array in homes:
					var cell: Vector2i = h[1]
					var c := grid.at(cell.x, cell.y)
					alts.append(c.altitude)
					by_biome[c.biome] = int(by_biome.get(c.biome, 0)) + 1
					if float(suit[cell]) > 1.0:
						sheltered += 1
			var total: int = 0
			for n in counts:
				total += n
			alts.sort()
			print("  %-9s %-8s expected %.1f/map, placed %s (total %d)  altitude %s  biome %s  in cover %d"
					% [profile.id, data.id, expected_sum / seeds, counts, total,
					"%d..%d" % [alts[0], alts[alts.size() - 1]] if alts.size() > 0 else "-",
					by_biome, sheltered])
	quit(0)
