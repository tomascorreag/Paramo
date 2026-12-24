class_name AnimalData
extends Resource

# ============================================================================
# AnimalData
# ============================================================================
#
# One animal species: how many live on a mountain, where on it, and how one
# moves. The fauna counterpart of PlantObjectData. Numbers come from
# design/fauna.md and design/fauna_common12.md; each export says which.
#
# Placement is the flora painter's shape on purpose (dev-notes/flora.md):
#   suitability(cell) = biome weight × altitude term × shelter term
# with the altitude term the same plateau-with-Gaussian-shoulders, σ 3
# half-steps, so a band means the same thing for a plant and an animal.
# Whether the species is on THIS mountain at all is EcosystemProfile.fauna_scale.
#
# ============================================================================

## Stable id, the key in EcosystemProfile.fauna_scale.
@export var id: StringName = &""
## Names, field notes and photographs, printed by the bitácora.
@export var species: SpeciesData
@export var scene: PackedScene

## How an animal comes and goes while the player is watching. Out of view, both
## simply appear and vanish.
##   FADE        fades in and out at its home cell. For small animals, which
##               read as slipping into the grass.
##   OFF_SCREEN  never appears or vanishes in view: it walks out of frame to
##               go in, and waits for its home to leave the frame to come out.
##               For large animals, whose fade reads as a glitch.
enum Appearance { FADE, OFF_SCREEN }
@export var appearance: Appearance = Appearance.FADE

@export_group("Abundance")
## Expected individuals per 100 cells of fully suitable ground (suitability 1).
## A design number: no density has been measured for this genus in the páramo
## (fauna_common12.md, "Abundance, measured"). The tier and encounter rate it is
## set from are in the species' .tres comment.
@export var per_100_suitable_cells: float = 1.0
## Hard cap per map, whatever the habitat sums to.
@export var max_per_map: int = 8
## Two home cells are at least this far apart (Chebyshev).
@export var min_home_spacing: int = 3

@export_group("Habitat")
## TerrainCell.Biome → weight in [0, 1]. A biome missing here is never used.
@export var biome_weight: Dictionary = {}
## Inclusive altitude band in half-steps (the `h` of fauna.md), with Gaussian
## shoulders of σ 3 outside it — ObjectPainter._altitude_term's shape.
@export var altitude_band: Vector2i = Vector2i(0, 32)
## Object kinds that count as cover (fauna.md habitat code F = frailejonal:
## the Espeletia kinds). A home cell with one within `shelter_radius` gets
## × (1 + shelter_bonus).
@export var shelter_kinds: Array[StringName] = []
@export var shelter_radius: int = 2
@export var shelter_bonus: float = 0.0

@export_group("Activity")
## How much of the population is out, by hour, in a DRY season: keyframes
## (hour 0..24, fraction 0..1), sorted by hour, linear between keys and
## wrapping through midnight. Empty = always out.
##
## Keyframes rather than a Curve resource: they are authored from papers that
## say "peak 02:00–03:00", and a Curve's tangents serialise per point and are
## easy to leave non-linear by accident in the inspector.
@export var activity_dry: PackedVector2Array = PackedVector2Array()
## The same for a WET season. Empty = use activity_dry.
@export var activity_wet: PackedVector2Array = PackedVector2Array()
## Multiplier on activity at full rain intensity (linear from 1 at no rain).
## 1 = rain changes nothing. Default 0.75: a mild "most animals shelter from
## rain" assumption; set per species from evidence where any exists.
@export_range(0.0, 1.0, 0.05) var rain_activity_scale: float = 0.75

@export_group("Behaviour")
## How far from home a wander goes, in walk cost (≈ cells).
@export var home_radius: float = 5.0
## Seconds standing between wanders.
@export var idle_min: float = 1.5
@export var idle_max: float = 5.0
## Chance per idle that the animal only turns to look another way.
@export_range(0.0, 1.0, 0.05) var look_chance: float = 0.35
## Player within this many cells (Manhattan) → flee. 0 = never flees.
@export var flee_distance: int = 3
## Animation speed while fleeing, × the sheet's fps. Root motion follows, so
## this is the run speed too.
@export var flee_fps_scale: float = 1.6
## How far a flight goes, in walk cost.
@export var flee_radius: float = 6.0

@export_group("Bitacora")
## Body length, shortest and longest adult, in cm.
@export var length_cm: Vector2i = Vector2i.ZERO
## The scene's own MotionSheet, and which of its frames the page prints in a row.
@export var sheet: MotionSheet
@export var page_frames: PackedInt32Array = PackedInt32Array()

@export_group("Camera trap")
## Real camera-trap photographs of this species, shown for the pictures a
## CameraTrap takes of it. Empty = a camera ignores the species. Adding one:
## scripts/tools/bake_trap_photos.gd.
@export var trap_photos: Array[TrapPhotoData] = []


## The page's row of poses, cut from the sheet.
func page_figures() -> Array[Texture2D]:
	var out: Array[Texture2D] = []
	if sheet == null:
		return out
	for frame: int in page_frames:
		var tex := AtlasTexture.new()
		tex.atlas = sheet.texture
		tex.region = sheet.regions[frame]
		out.append(tex)
	return out


## Habitat suitability in [0, 1+bonus] of a ground cell, before shelter.
func base_suitability(biome: int, altitude: int) -> float:
	var w: float = float(biome_weight.get(biome, 0.0))
	if w <= 0.0:
		return 0.0
	return w * altitude_term(altitude)


## Fraction of the population that wants to be out, in [0, 1].
## `hour` 0..24, `rain` the live intensity 0..1.
func activity(hour: float, dry: bool, rain: float) -> float:
	var keys := activity_wet if (not dry and not activity_wet.is_empty()) else activity_dry
	var a: float = 1.0 if keys.is_empty() else sample_hours(keys, hour)
	return clampf(a * lerpf(1.0, rain_activity_scale, clampf(rain, 0.0, 1.0)), 0.0, 1.0)


## Linear interpolation over hour keyframes that wraps through midnight.
static func sample_hours(keys: PackedVector2Array, hour: float) -> float:
	var n := keys.size()
	if n == 1:
		return keys[0].y
	var h := fposmod(hour, 24.0)
	for i in n:
		var a := keys[i]
		var b := keys[(i + 1) % n]
		var span: float = fposmod(b.x - a.x, 24.0)
		var into: float = fposmod(h - a.x, 24.0)
		if into <= span and span > 0.0:
			return lerpf(a.y, b.y, into / span)
	return keys[0].y


func altitude_term(altitude: int) -> float:
	var dd: float = 0.0
	if altitude < altitude_band.x:
		dd = float(altitude_band.x - altitude)
	elif altitude > altitude_band.y:
		dd = float(altitude - altitude_band.y)
	return exp(- (dd * dd) / (2.0 * 3.0 * 3.0))
