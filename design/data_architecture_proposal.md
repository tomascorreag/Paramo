# Data architecture: a shared species entry

**Status: built, 2026-12-23**, all three steps. The text below is the proposal as written; what differs:

- `TrapPhotoData` stayed, as a child of `PhotoData`: it adds `subject`, where the animal is in the picture, which only a trap photograph needs.
- `SpeciesData` has two named photos, `sheet` (herbarium) and `field`, instead of an array, because the page treats them differently.
- An animal's page prints the photographer's credit where a plant's has its herbarium sheet.
- Decisions: an animal is identified by finding it in a camera-trap photograph, and animals follow the plants in one section.

It covers how plants and animals should share what a field guide says about them, and where that sits among the other data resources.

![Every data structure, with the ones this added in orange](data_architecture.svg)

## The problem

`PlantObjectData` and `AnimalSpeciesData` both describe a species, and each keeps its own copy of the shared fields.

| Field | Plants | Animals |
|---|---|---|
| id | `ItemData.id` | own `id` |
| name key | `ItemData.name_key` | own `name_key` |
| grammatical gender | `ItemData.name_gender` | missing |
| scientific name | yes | yes |
| family, field notes | yes | missing |
| photographs | `photo`, `photo_live`, no credit | `trap_photos`, with credit |

Three things follow from this:

- The bitácora is typed to `PlantObjectData` from end to end (`FieldJournal.bitacora_species`, `JournalSpeciesPlate`, `PlantFacts`), so no animal can have a page.
- `ItemData` carries a name and a gender that only species fill in. Rocks and structures leave them empty.
- The only list of animals is the default value of `FaunaSpawner.species`. Tools and tests create a spawner just to read it.

[fauna_common12.md](fauna_common12.md) already has page-shaped research for 24 animals.

## The proposal

Hold a species entry instead of inheriting one.

```
ItemData                     id, icon, unlock_price, build_hint_key
├── StructureData
└── WorldObjectData          rocks
    └── PlantObjectData ──── species: SpeciesData ──┐
                                                    ├── photos: Array[PhotoData]
AnimalData ───────────────── species: SpeciesData ──┘
└── trap_photos: Array[PhotoData]
```

**`SpeciesData`** (new) is what a field guide prints: `name_key`, `name_gender`, `scientific_name`, `family`, `fact_keys`, `photos`. It has no id, because the plant or animal that holds it already has one.

**`PhotoData`** is `TrapPhotoData` renamed: a texture and its credit. Plants gain a place for credits. Theirs are CC0, so the credit can stay empty.

**`AnimalData`** is `AnimalSpeciesData` renamed, so the two names do not read as the same thing. Habitat, activity and behaviour stay on it. So does `trap_photos`, because which pictures a trap can take is a game rule.

**Size stays where it is.** `height_m` is a plant measure. An animal's page would print length or weight, so each kind phrases its own.

**Storage:** the entry is a sub-resource inside the same `.tres`, so a species is still one file.

### Code around it

- `AnimalRegistry.ALL` lists the animals. `FaunaSpawner`, the tools and the journal read it.
- `FloraCodex` becomes `SpeciesCodex`. It already stores bare ids, so its logic does not change.
- `SpeciesPage` is a small runtime object with what a journal page draws: id, `SpeciesData`, the derived phrases, and a row of figures. `for_plant()` fills it from `PlantFacts` and the growth stages, `for_animal()` from a new `AnimalFacts` and the animal's frames. `JournalSpeciesPlate` then draws a page without knowing which kind it has.

## Alternatives rejected

| Option | Why not |
|---|---|
| `SpeciesData` as a parent of `ItemData` | Rocks, ladders and fences would become species. |
| `AnimalData` extends `ItemData` | Animals would get a price, an icon and a tutorial line. |
| Copy the missing fields onto animals | Cheapest now, but the journal would still need two code paths. |
| Share habitat as well (altitude band, biome weights) | The shapes look alike, but plants roll a density per cell and animals choose homes. Merging them risks moving every plant on every map for little gain. |

## Risks

- **The tutorial would break.** Its "identify another species" step finishes on any new codex entry (`_on_discovered`, and `known.size() < 2` in `_step_applies`). If a camera-trap photo counts as a discovery, a rabbit would complete it, and the trap is unlocked from the start. The step has to count plants only.
- **Moved fields are lost silently.** When a property leaves a script, Godot ignores the old line in the `.tres`. All nine species files have to be rewritten in the same change.
- **Animal pages may not fit.** A page has a slot for a herbarium sheet, which animals do not have, and the rabbit has only one openly licensed photograph. An empty slot is supported, but nobody has looked at such a page.

## Steps

1. **Move the data.** Add `SpeciesData` and `PhotoData`, rewrite the nine files, update the readers. Check: every bitácora page rendered before and after in both languages is pixel-identical, the full test suite passes, and the sim gives identical runs.
2. **Open the lists.** Add `AnimalRegistry`, rename the codex, make the tutorial step count plants only. Check: a test that discovers a rabbit during that step and expects it to stay open.
3. **Animal pages.** Add `SpeciesPage` and `AnimalFacts`, then the conejo's page. Check: `test_journal_bitacora.gd` measures it in both languages, and someone looks at it.

Steps 1 and 2 change nothing the player sees. Do them only when step 3 is actually next; without animal pages they are churn.

## Decisions (both taken as recommended)

1. **How is an animal identified?** Recommended: by a camera-trap photograph. It gives the trap a purpose beyond its viewer and keeps inspecting for things that stand still. The alternative is right-clicking a live animal, which flees within 3 cells.
2. **Do animals share the plants' section or get their own?** Recommended: one section, plants first and then animals. The page turning already works on a single list.

## Rules for new data

- One file per thing the player could name, such as a plant, an animal or a structure.
- Extend a class only when every field of the parent makes sense on the child. Otherwise hold a resource.
- Numbers that belong to one system go in one profile resource, so the sim can override them with `Node.profile:property`.
- Refer to other data by id only where a test checks that the id exists.
- State that changes during a run (`CellData`, `TerrainCell`) is never a resource.
