@tool
class_name SpeciesData
extends Resource

## What a field guide says about a species, plant or animal: its names, its field notes
## and its pictures. PlantObjectData and AnimalData each HOLD one (`species`) instead of
## deriving from it, so a rock never has a binomial and a rabbit never has a price.
##
## No id: the plant or the animal that holds this already has one.

## TRANSLATION KEY of the common name (`FLORA_*`, `FAUNA_*`), lowercase in the CSV. An
## unlisted key fails in tests/test_localization.gd.
@export var name_key: StringName = &""

## Grammatical gender of `name_key`'s noun, for the languages that inflect: the Spanish
## article agrees ("un chusque" but "una cortadera"). Authored, not inferred from the
## ending, which does not decide the words this project has (`chusque` and `chite` end in
## -e and are masculine). One value per species, which holds while es_CO is the only
## gendered locale.
enum NameGender {
	MASCULINE,
	FEMININE,
}
@export var name_gender: NameGender = NameGender.MASCULINE

## Latin binomial, the same in every language, so literal text and not a key.
@export var scientific_name: String = ""

## Family, lowercase ("asteraceae").
@export var family: String = ""

## Translation keys of the field notes, two or three; the page prints one per showing.
## NARRATIVE_-prefixed, because they are prose in sentence case.
@export var fact_keys: PackedStringArray = []

## The bitácora's first polaroid: a plant's herbarium sheet. Null for an animal, whose
## page prints a second field note there instead.
@export var sheet: PhotoData = null

## The second polaroid: the living thing, square.
@export var field: PhotoData = null
