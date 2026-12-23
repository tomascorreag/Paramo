@tool
class_name PlantObjectData
extends WorldObjectData

# ============================================================================
# PlantObjectData
# ============================================================================
#
# WorldObjectData specialization for plant-like occupants whose `variants`
# array represents *growth stages* rather than random variations:
#
#   variants[0] = newly planted
#   variants[N-1] = mature
#
# The consumer (e.g. Frailejon) advances `growth_stage` over time and swaps
# the Sprite2D texture to `variants[growth_stage]`.
#
# ============================================================================


## Probability per in-game hour that the plant advances one growth stage.
## 0.0 disables growth; 1.0 advances every hour. Ignored once the plant has
## reached the final variant (variants.size() - 1).
@export_range(0.0, 1.0) var growth_chance: float = 0.1

## Water-proximity bias for procgen placement. When > 0, the per-cell density
## roll in ObjectPainter.assign_object_kinds is multiplied by
##   exp(-water_affinity * dist_to_water^2)
## where `dist_to_water` is the 4-connected BFS step count from the cell to
## the nearest WATER cell on the TerrainGrid (a cell touching water has
## dist=1). Larger values produce a tighter ring around lakes/rivers:
##   0.05 → reach ~6 cells (gentle pull toward shorelines)
##   0.25 → reach ~3 cells (frailejón cluster on the bank)
##   1.00 → reach 1–2 cells (water-locked)
## When == 0 (default), the term is dropped — placement is uniform with
## respect to water, matching `preferred_altitude <= 0` opt-out semantics.
## When < 0 the sign flips the term to AVOIDANCE:
##   1 - exp(-|water_affinity| * dist_to_water^2)
## so the kind is suppressed on the shore and reaches full density a few cells
## inland — dry-site species (tussock grass, xeromorphic shrubs). Half
## strength sits at dist = sqrt(ln 2 / |affinity|):
##   -0.3  → half at 1.5 cells (shoreline only)
##   -0.1  → half at 2.6 cells
##   -0.03 → half at 4.8 cells
## Measure before choosing either sign: on level1 two thirds of the eligible
## ground lies within 10 cells of water (lake + river), so even +0.02 zeroes
## the far half of the map (exp(-0.02·13²) = 0.03). A "gentle pull" is
## ~0.005; see report_flora_scatter.gd.
##
## Plant-only because real-world plant distributions track water tables;
## boulders don't, so this lives on PlantObjectData rather than the base
## WorldObjectData. ObjectPainter checks `data is PlantObjectData` before
## reading this.
@export var water_affinity: float = 0.0

## Whether spawned instances get the reparented drop shadow. Every shadow is a
## second CanvasItem with its own shader, and canvas-item count is the measured
## web-frame lever (dev-notes/performance.md), so ground cover (grasses, bamboo)
## opts out; only the species with a real silhouette (rosettes, shrubs) cast one.
@export var casts_shadow: bool = true

## Accumulated trample damage that costs the plant ONE growth stage, in the
## same units RegrowthManager wears grass in: a visitor step is
## `trample_per_step` (0.18) and the player's own step is a tenth of that. A
## plant drops a stage each time the damage fills, and is freed when it is
## trampled at stage 0 — so a mature four-stage plant takes
## `4 * trample_resistance / 0.18` crossings to clear.
##
## Damage decays at `Frailejon._TRAMPLE_HEAL_PER_DAY` (0.15/day, the grass
## ledger's own recovery rate), which is NOT scaled by this value. So the
## break-even traffic is the same ~0.83 crossings a day for every species, and
## this field sets only how long the killing takes above that line. At a
## well-used 3 crossings a day: tussock 3 days, cushion 6, cortadera 8,
## chuscal 12, shrub 15, rosette 31 — a fence, or a route that moves, is the
## counterplay.
##
## Ordering is against the GRASS, since both are visible on the same cell: at
## 0.18 a cell wears bare in ~5.5 crossings, so a tussock at 0.3 flattens just
## before the ground under it does, and a 3 m rosette at 3.0 long outlives the
## track.
##
## 0 makes the plant immune, which is the knob for isolating the mechanic in
## the balance sim.
@export var trample_resistance: float = 1.0

## Sway material, or null for a plant that does not move. Shared by every
## instance of the species — the per-plant variation comes from the item's own
## origin inside the shader, not from a duplicated material, so this stays one
## resource and one shader program no matter how many are on the mountain.
##
## Only ground cover is authored with one. A frailejon is a thick woody trunk
## under dense marcescent leaves and is the thing in a paramo that visibly does
## NOT move; the grasses and the bamboo are what the wind is legible in. That
## it is also the cheaper answer is a coincidence worth taking.
##
## Frailejon applies it to both of its CanvasItems (the Sprite2D and its own
## _draw, which carries the extra individuals of a clumped cell) and pushes
## `wind_region` per instance whenever the growth stage changes.
@export var wind_material: ShaderMaterial = null

@export_group("Shop")
## The glyph the radial menu sows this species with. Null means the player cannot buy or
## sow it: the grasses colonise, they are not planted.
@export var sow_icon: Texture2D = null

## One-time price in tokens (UnlockState). At or under the frailejón's: the shrubs are the
## cheap ground cover a restoration crew sows first, and the other Espeletia are the
## frailejón of a different mountain.
@export var unlock_price: float = 10.0

## Translation key of the tutorial's planting line for this species. Empty falls back to
## the step's generic line.
@export var build_hint_key: StringName = &""

@export_group("Bitacora")
## Latin binomial, printed on the journal's bitacora page under the common
## name. Capitalised genus is botanical convention; it is NOT a translation
## key (a binomial is the same in every language) and the lowercase-UI test
## never sees it because it lives here, not in the CSV.
@export var scientific_name: String = ""

## Botanical family, lowercase ("asteraceae"). Printed as data, untranslated.
@export var family: String = ""

## Typical mature height in metres, from design/flora.md's species table.
@export var height_m: float = 0.0

## Translation keys of the species' field notes, one per fact, in print
## order. 2-3 per species; the page holds 12 Tiny5-8 lines of them in total
## (tests/test_journal_bitacora.gd measures the wrapped height in both
## locales). NARRATIVE_-prefixed: these are prose in the notebook's voice,
## written in sentence case with proper nouns ("Colombia", "Sphagnum"), which
## the lowercase-chrome rule exempts by that prefix. tests/test_localization.gd
## scans the .tres for the keys, so an unlisted one fails there rather than
## printing as "NARRATIVE_FLORA_FACT_X_1".
@export var fact_keys: PackedStringArray = []

## The page's first polaroid — the species' herbarium sheet (a GBIF CC0
## voucher), baked to 216x216 by scripts/tools/bake_flora_photos.gd
## (assets/sprites/flora/photos/<id>.png, or the `_palette` copy: the one
## pointed at is the one shown). Printed AS A PHOTOGRAPH, over the page, not
## through the ink shader. Null prints no polaroid and leaves its quadrant
## empty. Provenance is in THIRD-PARTY-NOTICES.md.
@export var photo: Texture2D = null

## The page's second polaroid — the field photograph (iNaturalist CC0, see
## assets/photos/flora/live_sources.csv), `<id>_live.png`. A species with no
## CC0 field photo gets a DETAIL of its herbarium sheet from the bake instead,
## so both polaroids are always there.
@export var photo_live: Texture2D = null
