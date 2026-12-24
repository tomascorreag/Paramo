class_name AnimalRegistry
extends RefCounted

## Every animal species. A new one is a `.tres` under resources/fauna/ and a line here;
## where it lives is EcosystemProfile.fauna_scale. The bitácora lists them in this order,
## after the plants.
##
## Unlike ObjectRegistry this loads the animals' scenes with it (AnimalData.scene), so a
## `--script` tool must reach it at runtime.
const ALL: Array[AnimalData] = [
	preload("res://resources/fauna/conejo.tres"),
]


static func data_for(id: StringName) -> AnimalData:
	for data: AnimalData in ALL:
		if data.id == id:
			return data
	return null
