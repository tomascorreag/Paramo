class_name CinematicShot
extends Resource

## One rendered shot: a dressed mountain, a frozen time of day, where the player
## starts, and a timeline of beats. Rendered by scripts/tools/render_cinematic.py.
##
## LOOPING: the shot loops when its beats bring the player back to `start_cell`
## and leave them facing `start_facing` (the director warns when they don't).
## Positions then match exactly at the cut; shader phase (wind, water) does not,
## which is what `crossfade_seconds` hides.

@export var set_dressing: CinematicSet
## Output basename under cinematics_out/.
@export var name: String = "shot"
## en_GB / es_CO. Applied through TranslationServer, NOT LocaleManager, so a
## render never rewrites the player's saved language.
@export_enum("en_GB", "es_CO") var locale: String = "en_GB"
## Window pixels per world texel, pinned so the framing does not follow the
## monitor. 4 at 1920x1080 is the game's 1080p view (480x270 of world).
@export_range(1, 12) var pixel_scale: int = 4
## Follow camera's Camera2D.position_smoothing_speed for the shot. The game's
## player camera is 1.0, which trails a walk by about a second; higher keeps
## the player nearer the centre. 0 keeps the game's value.
@export_range(0.0, 20.0, 0.5) var camera_follow_speed: float = 4.0

@export_group("World")
## TimeManager.time_of_day [0..1), frozen for the whole shot. ~0.45 midday,
## ~0.9 night (the player lights the lantern between 0.75 and 0.28).
@export_range(0.0, 1.0, 0.005) var time_of_day: float = 0.45
## Season look (resources/seasons/dry.tres / wet.tres). Null keeps season 1's.
@export var season: SeasonProfile
## Rain intensity held for the shot, 0 = dry.
@export_range(0.0, 1.0, 0.05) var rain: float = 0.0
## Plant/grass sway strength held for the shot (wind.gdshader's
## wind_intensity, 0-2). Negative = the profile's curve at `time_of_day`,
## which peaks at 1.0 around midday.
@export_range(-1.0, 2.0, 0.05) var wind: float = -1.0
## Species already identified when the shot starts (SpeciesCodex.discover, no
## toast, no flash): what the bitácora can show without INSPECT beats.
@export var known_species: Array[StringName] = []
## Whether visitors spawn. Off by default: a crowd makes the loop non-repeating.
@export var visitors: bool = false

@export_group("Timeline")
## Ladders standing from the first frame, foot cell -> top cell. The top must
## be NE or NW of the foot and 1-4 cubes higher (Ladder.validate). Built
## without the spawn flash, and walk routes are planned through them.
@export var ladders: Dictionary[Vector2i, Vector2i] = {}
@export var start_cell: Vector2i = Vector2i.ZERO
@export_enum("SW", "SE", "NE", "NW") var start_facing: int = 1
@export var beats: Array[CinematicBeat] = []
## Remove every plant and rock on the cells the WALK_TO beats will cross, so
## the player never shares a cell (and a sort position) with vegetation.
@export var clear_walk_route: bool = true

@export_group("Animal")
## One scripted animal, running `animal_beats` beside the player's `beats`.
## Null = none. With one, the wild fauna stays off: its wandering is random, so
## it would not be where it started when the shot loops.
@export var animal: AnimalData
@export var animal_start_cell: Vector2i = Vector2i.ZERO
@export_enum("SW", "SE", "NE", "NW") var animal_start_facing: int = 1
## WALK_TO (with `flee`), WAIT and FACE only. Scripted, so the player does not
## scare it: keep it more than AnimalData.flee_distance away, or have it bolt.
## Loops when it ends on `animal_start_cell` facing `animal_start_facing`.
@export var animal_beats: Array[CinematicBeat] = []

@export_group("Loop")
## Extra seconds rendered after the last beat and blended over the opening by
## the render script, so the loop point has no shader-phase pop. 0 = hard cut.
@export var crossfade_seconds: float = 1.0
## Seeds randi() for the shot (which inspect line is said, exclamation or not).
@export var rng_seed: int = 1
