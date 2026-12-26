class_name BurnState
extends RefCounted

## One burning cell, as FireManager keeps it from ignition to burnout or douse.
##
## `vfx`, `plant` and `grass_layer` can be freed while the fire lives: a plant is
## trampled or built over, a layer goes with its map. Reading a freed object into a typed
## variable is an error that stops the caller, so consumers go through the `live_`
## functions, which answer null.

## Seconds since ignition. Drives the intensity ramp.
var age: float = 0.0
## Grass left to burn; the fire is out of fuel at 0. Drives the dissolve and burnout.
var fuel: float = 1.0
## What `fuel` started at. The dissolve and the flame size are read against it, so a
## high-fuel tutorial fire looks like a normal one at full burn.
var fuel_max: float = 1.0
## This fire's own intensity ceiling. Some fires stay small; see FireDynamics.intensity.
var max_intensity: float = 1.0
## Never spreads, and rain does not put it out; lit at full heat. The FTUE's scripted fire only; see FireManager.ignite.
var contained: bool = false
## What ignition painted over, for putting the grass back.
var grass_coord: Vector2i = Vector2i(-1, -1)
var grass_layer: TileMapLayer = null
## Null in the headless sim, which runs fire without drawing it.
var vfx: BurningCellVFX = null
## The plant charring with the tile, or null.
var plant: WorldOccupant = null


func fuel_fraction() -> float:
	return clampf(fuel / maxf(fuel_max, 0.0001), 0.0, 1.0)


func live_vfx() -> BurningCellVFX:
	return vfx if is_instance_valid(vfx) else null


func live_plant() -> WorldOccupant:
	return plant if is_instance_valid(plant) else null


func live_layer() -> TileMapLayer:
	return grass_layer if is_instance_valid(grass_layer) else null
