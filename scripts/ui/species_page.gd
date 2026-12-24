@tool
class_name SpeciesPage
extends RefCounted

## What one page of the bitácora prints, whichever kind of thing the species is: the shared
## entry (SpeciesData), a row of small figures, and the facts its kind can state. The plate
## draws this and never asks whether it has a plant or an animal.

var id: StringName
var species: SpeciesData
## The row under the binomial: a plant's growth stages, an animal's poses.
var figures: Array[Texture2D] = []
## The player's own camera-trap pictures of it (SpeciesCodex.pictures_of).
var pictures: Array[Dictionary] = []

var _plant: PlantObjectData = null
var _animal: AnimalData = null


static func of_plant(data: PlantObjectData) -> SpeciesPage:
	var page := SpeciesPage.new()
	page.id = data.id
	page.species = data.species
	page.figures = data.variants
	page._plant = data
	return page


static func of_animal(data: AnimalData) -> SpeciesPage:
	var page := SpeciesPage.new()
	page.id = data.id
	page.species = data.species
	page.figures = data.page_figures()
	page._animal = data
	return page


## The game facts, one phrase each, in the current language.
func fact_lines(ecosystems: Array[EcosystemProfile]) -> PackedStringArray:
	if _plant != null:
		return PlantFacts.lines(_plant, ecosystems)
	return AnimalFacts.lines(_animal, ecosystems)


## The photograph of the living thing: the first picture the player found of it, or the
## authored one when there is none (a plant; a preview or test with no codex).
func field_photo() -> PhotoData:
	return pictures[0]["photo"] as PhotoData if not pictures.is_empty() else species.field
