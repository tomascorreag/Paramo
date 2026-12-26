extends GutTest

# ShippingMap names level1's terrain and ecosystem for the tools. This is what keeps
# it on the mountain the game loads; test_sim_determinism checks the sim uses it.


# What level1 sets on its ProceduralWorld, read from the scene without instancing it.
func _level1_overrides() -> Dictionary:
	var state := (load(ShippingMap.SCENE) as PackedScene).get_state()
	for node in state.get_node_count():
		if state.get_node_name(node) != &"ProceduralWorld":
			continue
		var out := {}
		for prop in state.get_node_property_count(node):
			out[state.get_node_property_name(node, prop)] = state.get_node_property_value(node, prop)
		return out
	return {}


func test_it_is_the_map_main_loads() -> void:
	assert_true(FileAccess.get_file_as_string("res://scenes/main.tscn").contains(ShippingMap.SCENE))


func test_it_matches_level1() -> void:
	var level1 := _level1_overrides()
	assert_eq((level1[&"generation_params"] as Resource).resource_path, ShippingMap.PARAMS_PATH)
	assert_eq(level1[&"ecosystem_override"], ShippingMap.ECOSYSTEM)
	assert_eq(ShippingMap.ecosystem().id, ShippingMap.ECOSYSTEM)


func test_params_are_a_copy_with_the_seed_set() -> void:
	var shipped := load(ShippingMap.PARAMS_PATH) as TerrainGenerationParams
	var before := shipped.seed
	var params := ShippingMap.params(before + 1)
	assert_eq(params.seed, before + 1)
	assert_eq(shipped.seed, before)
	assert_eq(params.top_altitude, shipped.top_altitude)
	assert_eq(params.biome_bands.size(), shipped.biome_bands.size())
