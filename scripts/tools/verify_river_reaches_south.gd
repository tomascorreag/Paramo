@tool
extends SceneTree

# Sweeps a range of seeds of one map for the river_reaches_south invariant alone, by
# the check verify_terrain_invariants.gd runs over all its scenarios.
#
# Usage:
#   godot --headless --path . --script res://scripts/tools/verify_river_reaches_south.gd -- 200

const Invariants := preload("res://scripts/tools/verify_terrain_invariants.gd")


func _init() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var n: int = 100
	if args.size() > 0:
		n = int(args[0])
	var params := TerrainGenerationParams.new()
	params.width = 48
	params.height = 48
	params.top_altitude = 16
	params.noise_frequency = 0.05
	params.noise_strength = 0.6
	params.weight_n = 1.0
	params.weight_ne = 0.6
	params.weight_nw = 0.6
	params.disc_center_x_frac = 0.35
	params.disc_center_y_frac = 0.35
	params.disc_radius_frac = 0.55
	params.disc_edge_jitter = 0.35
	params.lake_radius = 2.8
	params.lake_back_margin = 2
	params.south_bias = 1.0
	params.max_drop_cubes = 4

	var failures: Array[int] = []
	for s in n:
		params.seed = s
		var grid: TerrainGrid = TerrainGenerator.generate(params)
		if not Invariants._check_river_reaches_south(grid, params).is_empty():
			failures.append(s)

	print("--- river-reaches-south sweep ---")
	print("seeds tested: %d" % n)
	print("failures: %d" % failures.size())
	for s in failures:
		print("  seed %d FAILED" % s)
	quit(0 if failures.is_empty() else 1)
