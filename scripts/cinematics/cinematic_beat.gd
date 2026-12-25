class_name CinematicBeat
extends Resource

## One step of a CinematicShot's timeline. The director runs beats in order;
## each finishes before the next starts. Only the fields a kind names are read.

enum Kind {
	WALK_TO,        ## walk the pathfinder's route to `cell`
	WAIT,           ## stand for `seconds`
	FACE,           ## turn to `facing` on the spot
	INSPECT,        ## identify the plant on `cell` (toast, voice, flash) as the verb does
	OPEN_JOURNAL,   ## raise the book; on `species` (the bitácora) if set, else the run spread
	CLOSE_JOURNAL,  ## lower the book
	SNAPSHOT,       ## save this frame as cinematics_out/<shot name>[_<species>].png
}

@export var kind: Kind = Kind.WALK_TO
## WALK_TO target / INSPECT target.
@export var cell: Vector2i = Vector2i.ZERO
## WAIT length. On every other kind: extra hold AFTER the beat finishes.
@export var seconds: float = 0.0
## FACE: GridWalker.FACING_* (0 SW, 1 SE, 2 NE, 3 NW).
@export_enum("SW", "SE", "NE", "NW") var facing: int = 1
## OPEN_JOURNAL: species id whose bitácora page to show (empty = run spread).
## SNAPSHOT: optional suffix for the file name.
@export var species: StringName = &""
## WALK_TO in CinematicShot.animal_beats: bolt at the species' flee speed
## (AnimalData.flee_fps_scale) instead of its ordinary one.
@export var flee: bool = false
