@tool
class_name ObjectRegistry
extends RefCounted

## Every kind of thing that stands on a cell as a sprite: rocks and plants. The one
## list. A new species is a `.tres` under resources/objects/ and a line here; where it
## grows is its EcosystemProfile, and its icon, price and tutorial line are on the
## resource, so the shop, the wheel, the bitácora and the scatter all pick it up.
##
## ORDER MATTERS. The scatter draws from the object rng kind by kind in this order, so
## appending changes nothing above it and reordering reshuffles every mountain. It is
## also the order the shop, the wheel and the bitácora list the species in.
##
## Data only: the scenes stay on ObjectPainter, because a scene here would make every
## script that asks for a name load the plant's own script and its autoloads.
##
## `frailejon` is Espeletia grandiflora. The id predates the species list and is keyed on
## everywhere (FTUE, unlocks, sim), so it stays.
const ALL: Array[WorldObjectData] = [
	preload("res://resources/objects/rock.tres"),
	preload("res://resources/objects/rock_snow.tres"),
	preload("res://resources/objects/rock_moss.tres"),
	preload("res://resources/objects/frailejon.tres"),
	preload("res://resources/objects/espeletia_barclayana.tres"),
	preload("res://resources/objects/espeletia_hartwegiana.tres"),
	preload("res://resources/objects/calamagrostis.tres"),
	preload("res://resources/objects/chusquea.tres"),
	preload("res://resources/objects/cortaderia.tres"),
	preload("res://resources/objects/hypericum.tres"),
	preload("res://resources/objects/arcytophyllum.tres"),
]

static var _by_id: Dictionary[StringName, WorldObjectData] = {}


## The registered data for `kind`, or null.
static func data_for(kind: StringName) -> WorldObjectData:
	if _by_id.is_empty():
		for data: WorldObjectData in ALL:
			_by_id[data.id] = data
	return _by_id.get(kind)


## `data_for`, or null for anything that is not a plant.
static func plant_for(kind: StringName) -> PlantObjectData:
	return data_for(kind) as PlantObjectData


static func kinds() -> Array[StringName]:
	var out: Array[StringName] = []
	for data: WorldObjectData in ALL:
		out.append(data.id)
	return out


static func plants() -> Array[PlantObjectData]:
	var out: Array[PlantObjectData] = []
	for data: WorldObjectData in ALL:
		if data is PlantObjectData:
			out.append(data as PlantObjectData)
	return out


## The species the player can buy and sow. Which of them a given mountain sells is
## EcosystemProfile.plantable.
static func sowable() -> Array[PlantObjectData]:
	return plants().filter(func(p: PlantObjectData) -> bool: return p.icon != null)


## Whether `kind` is one of the frailejones (genus Espeletia). Read off the
## data, not a list of ids, so a fourth species joins by being registered.
static func is_espeletia(kind: StringName) -> bool:
	var plant := plant_for(kind)
	return plant != null and plant.species.scientific_name.begins_with("Espeletia ")
