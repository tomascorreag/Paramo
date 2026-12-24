extends GutTest

# ObjectRegistry is the one species list. These hold what its consumers assume of it.


func test_ids_are_unique_and_resolve() -> void:
	var seen := {}
	for data: WorldObjectData in ObjectRegistry.ALL:
		assert_ne(data.id, &"", "%s has no id" % data.resource_path)
		assert_false(seen.has(data.id), "%s is registered twice" % data.id)
		seen[data.id] = true
		assert_same(ObjectRegistry.data_for(data.id), data)
	assert_null(ObjectRegistry.data_for(&"nonexistent"))
	assert_null(ObjectRegistry.plant_for(&"rock"), "a rock is not a plant")


func test_every_object_resource_is_registered() -> void:
	# A species whose .tres exists but was never listed simply never appears.
	for file: String in ResourceLoader.list_directory("res://resources/objects"):
		if not file.ends_with(".tres"):
			continue
		var data := load("res://resources/objects/" + file) as WorldObjectData
		assert_true(ObjectRegistry.ALL.has(data), "%s is not in ObjectRegistry.ALL" % file)


func test_every_mountain_sells_only_sowable_species() -> void:
	var sowable := ObjectRegistry.sowable().map(func(p: PlantObjectData) -> StringName: return p.id)
	assert_gt(sowable.size(), 0)
	for profile: EcosystemProfile in ObjectPainter._PROFILES:
		for id: StringName in profile.plantable:
			assert_has(sowable, id, "%s sells %s, which has no icon" % [profile.id, id])


func test_the_shop_and_the_wheel_offer_the_same_species() -> void:
	var sowable: Array[StringName] = []
	for plant: PlantObjectData in ObjectRegistry.sowable():
		sowable.append(plant.id)
	var planted: Array[StringName] = []
	for action: TileAction in TileInteractionController._all_actions():
		if action is ActionPlantSpecies:
			planted.append((action as ActionPlantSpecies).species)
	assert_eq(planted, sowable)
	var journal: Node = autofree(load("res://scenes/ui/field_journal.tscn").instantiate())
	var flora := journal.get_node("%KnownFlora") as JournalKnownSet
	assert_eq(Array(flora.entry_ids), sowable.map(func(id: StringName) -> String: return String(id)))
	assert_eq(flora.textures.size(), sowable.size())


func test_every_id_an_ecosystem_or_an_animal_names_exists() -> void:
	# A missing id means "does not live here", so a mistyped one is silent: the species is
	# simply never seen.
	var animals: Array[StringName] = []
	for animal: AnimalData in AnimalRegistry.ALL:
		animals.append(animal.id)
		for id: StringName in animal.shelter_kinds:
			assert_has(ObjectRegistry.kinds(), id, "%s shelters by %s" % [animal.id, id])
	var grown := {}
	for profile: EcosystemProfile in ObjectPainter._PROFILES:
		for id: StringName in profile.density_scale:
			assert_has(ObjectRegistry.kinds(), id, "%s grows %s" % [profile.id, id])
			grown[id] = true
		for id: StringName in profile.plantable:
			assert_has(profile.density_scale, id, "%s sells %s but does not grow it" % [profile.id, id])
		for id: StringName in profile.fauna_scale:
			assert_has(animals, id, "%s is home to %s" % [profile.id, id])
	for file: String in DirAccess.get_files_at("res://resources/fauna"):
		var data := load("res://resources/fauna/" + file) as AnimalData if file.ends_with(".tres") else null
		if data != null:
			assert_true(AnimalRegistry.ALL.has(data), "%s is not in AnimalRegistry.ALL" % file)
	for plant: PlantObjectData in ObjectRegistry.plants():
		assert_has(grown, plant.id, "%s grows on no mountain" % plant.id)
