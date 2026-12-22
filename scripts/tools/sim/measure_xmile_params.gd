@tool
extends SceneTree

# ============================================================================
# measure_xmile_params.gd — terrain constants for design/paramo_sim.xmile.
# ============================================================================
#
# The XMILE model is an aggregate (one number per stock), so the per-cell
# rules in FireManager collapse into a few spatial averages that depend only
# on the generated terrain. This measures them on the same seeds and the same
# SimWorld the balance sim uses, through FireManager's own predicates, so the
# numbers cannot drift from the rules they summarise.
#
#   Godot --path . --headless --script res://scripts/tools/sim/measure_xmile_params.gd -- --runs 12 --seed0 1000
#
# Runs on the map the game ships; --map legacy is the terrain the model's current
# constants were measured on (dev-notes/sim-model.md).
#
# Prints one row per seed and the mean. Re-run after touching terrain
# generation, painting, or FireManager's ignition/spread predicates, and copy
# the means into the XMILE file's "measured" constants.
#
# Structure follows balance_sim.gd: work happens in _process, and autoloads
# are reached by node path, never as compile-time identifiers.
# ============================================================================

const _AUTOLOADS: Array = [
	["DisplayManager", "res://scripts/systems/display_manager.gd"],
	["TimeManager", "res://scripts/systems/time_manager.gd"],
	["Debug", "res://scripts/systems/debug.gd"],
	["FireManager", "res://scripts/systems/fire_manager.gd"],
	["ResourceLedger", "res://scripts/systems/resource_ledger.gd"],
	["SeasonManager", "res://scripts/systems/season_manager.gd"],
]
const _DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

var _ran: bool = false


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true
	quit(_run())
	return true


func _run() -> int:
	var runs: int = 12
	var seed0: int = 1000
	var map: String = SimScenarios.MAP_LEVEL1
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var i: int = 0
	while i < args.size():
		match args[i]:
			"--runs":
				i += 1
				runs = maxi(1, int(args[i]))
			"--seed0":
				i += 1
				seed0 = int(args[i])
			"--map":
				i += 1
				map = args[i]
		i += 1
	if map not in SimScenarios.MAPS:
		push_error("measure_xmile_params: unknown map '%s'. Known: %s" % [map, SimScenarios.MAPS])
		return 1

	_install_autoloads()
	var fm: Node = root.get_node("FireManager")
	fm.set_process(false)
	fm.set(&"spawn_vfx", false)
	var world: SimWorld = SimWorld.new()
	world.name = "SimWorld"
	root.add_child(world)

	var keys: Array[String] = ["bounds_cells", "grid_cells", "grass_cells",
			"ignition_share", "flat_grass_share", "spread_neighbours", "frailejones"]
	# Occupied cells per plant species (one occupant per cell; ground cover
	# draws several individuals on its one cell). The three Espeletia are
	# folded into "espeletia": a mountain only ever has one of them.
	var species_keys: Array[String] = ["espeletia", "calamagrostis", "chusquea",
			"cortaderia", "hypericum", "arcytophyllum"]
	keys.append_array(species_keys)
	var sums: Dictionary = {}
	for k in keys:
		sums[k] = 0.0
	print("seed," + ",".join(keys))

	for r in runs:
		world.pathfinder.clear_all_cell_penalties()
		world.pathfinder.clear_all_traversal_edges()
		world.regenerate(SimScenarios.terrain(map, seed0 + r), SimScenarios.ecosystem(map))
		fm.call(&"reset_to_world", world.pathfinder)
		var grid = fm.get(&"_grid")
		var b: Rect2i = grid.bounds()

		# Ignition: each sample draws a uniform cell in bounds and fires with
		# p = BASE * day * alt * water * climate on grass. ignition_share is the
		# terrain part, E[is_grass * alt * water] over that uniform draw.
		var ign_sum: float = 0.0
		var grass: int = 0
		var flat_grass: int = 0
		var spread_nb: int = 0
		for x in range(b.position.x, b.end.x):
			for y in range(b.position.y, b.end.y):
				var c := Vector2i(x, y)
				if not bool(fm.call(&"_is_grass", c)):
					continue
				grass += 1
				ign_sum += float(fm.call(&"_altitude_falloff", grid.altitude_center(c))) \
						* float(fm.call(&"_water_falloff", c))
				# Spread: only a flat source spreads, only to grass on the same flat.
				var cd = grid.get_tile(c)
				if not bool(fm.call(&"_is_flat", cd)):
					continue
				flat_grass += 1
				for d in _DIRS:
					var nb: Vector2i = c + d
					if bool(fm.call(&"_is_grass", nb)) \
							and bool(fm.call(&"_same_flat_level", cd, nb)):
						spread_nb += 1

		# Frailejones on the generated mountain: the three Espeletia species
		# (ids frailejon / espeletia_*), whichever this run's ecosystem drew.
		var frailejones: int = 0
		var per_species: Dictionary = {}
		for k in species_keys:
			per_species[k] = 0.0
		for child: Node in world.object_parent.get_children():
			if child.has_method(&"occupant_kind"):
				var kind: String = String(child.call(&"occupant_kind"))
				if kind == "frailejon" or kind.begins_with("espeletia"):
					frailejones += 1
					kind = "espeletia"
				if per_species.has(kind):
					per_species[kind] += 1.0

		var row: Dictionary = {
			"frailejones": float(frailejones),
			"bounds_cells": float(b.size.x * b.size.y),
			"grid_cells": float(fm.call(&"grid_cell_count")),
			"grass_cells": float(grass),
			"ignition_share": ign_sum / float(b.size.x * b.size.y),
			"flat_grass_share": float(flat_grass) / maxf(1.0, float(grass)),
			"spread_neighbours": float(spread_nb) / maxf(1.0, float(flat_grass)),
		}
		row.merge(per_species)
		var cols: PackedStringArray = [str(seed0 + r)]
		for k in keys:
			sums[k] += row[k]
			cols.append("%.4f" % row[k])
		print(",".join(cols))

	var mean_cols: PackedStringArray = ["mean"]
	for k in keys:
		mean_cols.append("%.4f" % (sums[k] / float(runs)))
	print(",".join(mean_cols))
	fm.call(&"detach_world")
	world.free()
	return 0


func _install_autoloads() -> void:
	for entry in _AUTOLOADS:
		if root.has_node(NodePath(entry[0])):
			continue
		var node := Node.new()
		node.set_script(load(entry[1]) as Script)
		node.name = entry[0]
		root.add_child(node)
