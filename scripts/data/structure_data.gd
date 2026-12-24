@tool
class_name StructureData
extends ItemData

## Something the player builds: ladder, bridge, fence, camera trap. The data half only;
## where it may stand and what gets built is its TraversalBlueprint (or, for the trap,
## ActionBuildCameraTrap). Registered in ItemRegistry.STRUCTURES.

## Owned from the first frame of every run; placing one still costs. Structures only: a
## plant has to be identified before it can be bought, and this would skip that.
@export var starts_unlocked: bool = false

## Translation key of the tutorial's second-click line: what the x marks MEAN for this
## structure. Empty for one that is placed with a single click.
@export var endpoint_hint_key: StringName = &""
