class_name VisitorProfile
extends Resource

# ============================================================================
# VisitorProfile
# ============================================================================
#
# How a visitor behaves on the mountain: how far it strays, where it stops and
# for how long. The visitors' counterpart of AnimalSpeciesData. VisitorSpawner
# hands one to every body it spawns and reads the first three wander values
# itself, once per GROUP, because those waypoints are the party's trail; who
# arrives, when and how fast is the spawner's own.
#
# ============================================================================

## Seconds spent standing at the goal before heading back.
@export var linger_seconds: float = 6.0

## Fade in on arrival and out on departure. Visitors appear at a fixed cell, so
## without this they pop in and out at the same spot every time. The recolour
## shader multiplies by the node's modulate for exactly this.
@export var fade_seconds: float = 0.6

@export_group("Wandering")
## Chance that a leg is routed through detour waypoints at all. At 0 every
## visitor walks the pathfinder's optimal line, and a group sharing an entry and
## a goal walks it single-file — the shortest path is unique, so identical
## endpoints give identical routes.
@export_range(0.0, 1.0, 0.05) var wander_chance: float = 0.75
## Upper bound on detour waypoints per leg. Each one is a separate find_path, so
## this is also the per-leg pathfinding cost multiplier.
@export var wander_waypoints_max: int = 2
## How far off the straight line a waypoint may sit, in cells. Too large and the
## visitor visibly doubles back; too small and the detour is invisible.
## (Was 5, which at a 5-cell scatter routed people around whole hillsides and
## read as them not knowing where they were going.)
##
## This is the PARTY-scale radius — it separates one group's trail from the next
## group's. Within a group see member_wander_radius_cells.
@export var wander_radius_cells: int = 2

## How far a single member strays from its PARTY's shared waypoint, in cells.
## Deliberately much smaller than wander_radius_cells: at 0 the whole party walks
## one line, and at wander_radius_cells the group draw stops meaning anything
## because members scatter as far as parties do. 1 gives a couple of cells of
## width to a trail that is still recognisably one trail.
@export var member_wander_radius_cells: int = 1

## Seconds a visitor stands on each waypoint it reaches. Always — this is not a
## roll (that is rest_chance_per_step, below). See visitor.gd's header on why the stop is
## also what keeps a party's members from stacking.
@export var waypoint_pause_min: float = 1.5
@export var waypoint_pause_max: float = 4.0

## Longest a member will hold a waypoint waiting for the rest of its party
## (VisitorParty). This is the guarantee that a regroup can never deadlock: it
## applies whatever the party thinks, so a drop-out route nobody anticipated
## still resolves. Generous, because expiring it early defeats the regroup — it
## is a safety net, not a tuning knob for how long people wait.
@export var regroup_timeout_seconds: float = 20.0

## After a party regroups, each member waits a further 0..this before setting
## off. Without it the whole party leaves on one frame at near-identical pace
## along near-identical routes, which is exactly the stack the regroup was
## supposed to look better than.
@export var regroup_release_spread: float = 1.2

@export_group("Breathers")
## Chance, rolled when each step BEGINS, that the visitor stands still once that
## step lands. Per step rather than on a timer so a slow walker (fewer steps per
## minute) does not also stop more often than a fast one.
@export_range(0.0, 1.0, 0.01) var rest_chance_per_step: float = 0.04
@export var rest_seconds_min: float = 1.2
@export var rest_seconds_max: float = 3.5
