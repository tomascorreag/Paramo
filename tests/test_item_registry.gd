extends GutTest

# ItemRegistry is how the shop, the menu and the tutorial find an item without knowing
# whether it is a plant or a structure.


func test_every_structure_resource_is_registered() -> void:
	for file: String in ResourceLoader.list_directory("res://resources/structures"):
		if file.ends_with(".tres"):
			var data := load("res://resources/structures/" + file) as StructureData
			assert_true(ItemRegistry.STRUCTURES.has(data), "%s is not in STRUCTURES" % file)


func test_ids_are_unique_across_plants_and_structures() -> void:
	# One namespace: UnlockState, the ledger's sources and the tutorial key on the id alone.
	var seen := {}
	for structure: StructureData in ItemRegistry.STRUCTURES:
		assert_ne(structure.id, &"", "%s has no id" % structure.resource_path)
		assert_not_null(structure.icon, "%s has no icon" % structure.id)
		assert_false(seen.has(structure.id), "%s is registered twice" % structure.id)
		assert_null(ObjectRegistry.data_for(structure.id), "%s is also an object" % structure.id)
		assert_same(ItemRegistry.item_for(structure.id), structure)
		seen[structure.id] = true
	assert_same(ItemRegistry.item_for(&"frailejon"), ObjectRegistry.plant_for(&"frailejon"))
	assert_null(ItemRegistry.item_for(&"nonexistent"))


func test_only_plants_cost_water() -> void:
	for plant: PlantObjectData in ObjectRegistry.plants():
		assert_true(plant.costs_water(), plant.id)
	assert_false(ItemRegistry.item_for(&"rock").costs_water())
	for structure: StructureData in ItemRegistry.STRUCTURES:
		assert_false(structure.costs_water(), structure.id)


func test_the_shop_page_and_the_wheel_offer_every_structure() -> void:
	var ids: Array[StringName] = []
	for structure: StructureData in ItemRegistry.STRUCTURES:
		ids.append(structure.id)
	var journal: Node = autofree(load("res://scenes/ui/field_journal.tscn").instantiate())
	var page := journal.get_node("%KnownBuildings") as JournalKnownSet
	assert_eq(Array(page.entry_ids), ids.map(func(id: StringName) -> String: return String(id)))
	var built: Array[StringName] = []
	for action: TileAction in TileInteractionController._all_actions():
		if action.group == &"build":
			built.append(action.unlock_id)
	for id: StringName in ids:
		assert_has(built, id, "%s is on sale but not in the build menu" % id)
