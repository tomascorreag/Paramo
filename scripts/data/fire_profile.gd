class_name FireProfile
extends Resource

## Every number the wildfire's rules read: how often the world lights a fire, how one
## burns, how it spreads and what rain does to it. FireManager holds one and FireDynamics
## does the arithmetic with it, so the balance sim can try a value without a code edit:
## `--set FireManager.profile:spread_rate=0.2`.
##
## The game's is resources/fire/fire_profile.tres. How a fire LOOKS is not here; that is
## FireBlobTuning and BurningCellVFX.
##
## design/paramo_sim.xmile and scripts/tools/sim/fire_constants.py hold copies. Change
## both with this.

@export_group("Ignition")
## Chance per sampled cell, before every multiplier. With `ignition_samples` this is about
## samples x rate new fires tried per tick.
## 0.04 -> 0.01 (balance decision 2026-08-06): at 0.04 a 128-run sim sweep averaged ~2,450
## ignitions/run with ~150 concurrent fires, 90% burned out untouched and the bot's ~6
## douses/day were statistically irrelevant.
@export var ignition_rate_per_sample: float = 0.01
## Cells sampled per ignition tick.
@export var ignition_samples: int = 4
## Ceiling on simultaneously burning cells for IGNITION ONLY. Spread walks straight past
## it. MEASURED at a previous value of 80, 12 seeds: peak fires averaged 95 and hit 145.
## So it bounds how many fires the world STARTS, not how many burn.
@export var max_concurrent_burning: int = 64
## First day_count on which the world lights its own fires. 1 = the opening day (day_count
## 0) never spontaneously ignites, which is what the FTUE is built on: the player learns to
## walk, read the journal and build without a fire on the mountain. 0 is the pre-FTUE
## behaviour. Gates the random rolls only, never spread or the public ignite().
@export var first_ignition_day: int = 1
## Gaussian width of the day curve around noon, in fractions of a day.
@export var day_sigma: float = 0.18
## Ignition falls off as exp(-altitude / this).
@export var altitude_falloff_scale: float = 4.0
## Cells of water shelter: ignition ramps from 0 beside water to full at this distance.
@export var water_search_radius: int = 6

@export_group("Fuel")
## Fuel a grass tile starts with. The unit the burn rate is calibrated against; a tile with
## more fuel simply burns longer.
@export var fuel_default: float = 1.0
## +/- fraction of hashed per-tile variation on `fuel_default`, so neighbours do not burn in
## lockstep. Deterministic per cell.
@export var fuel_variance: float = 0.35
## Fuel burned per second at intensity 1. Chosen so a default tile's whole life lands near
## 10 s, which the flame budget assumes. See test_fire_dynamics.
@export var fuel_burn_per_second: float = 0.11

@export_group("Burn")
## Seconds from ignition to full intensity. The "slow at first" knob: a fresh fire spends
## this long climbing out of kindling before it is hot enough to spread.
@export var ramp_seconds: float = 3.0
## The last fraction of a tile's fuel over which the fire dies back to embers.
@export var ember_fuel_fraction: float = 0.25
## Intensity the die-back approaches as fuel runs out.
@export var ember_intensity: float = 0.35
## Each fire rolls its own ceiling between these at ignition, so a field mixes small fires
## that mostly char their tile with big ones that run away. The minimum sits just above
## `spread_min` so even the weakest can barely spread. A low-ceiling fire also burns its
## fuel slower and lives longer.
@export var max_intensity_min: float = 0.25
@export var max_intensity_max: float = 1.0

@export_group("Spread")
## Below this intensity a fire cannot spread at all.
@export var spread_min: float = 0.2
## Per-neighbour spread chance per second at intensity 1 and no rain, ramping
## quadratically from 0 at `spread_min`.
@export var spread_rate: float = 0.35

@export_group("Rain")
## Rain intensity at which spread reaches zero, linearly from full spread when dry.
@export var rain_spread_zero_at: float = 0.2
## Above this rain intensity, burning cells roll to go out.
@export var rain_extinguish_threshold: float = 0.33
## Chance per second of going out at rain 1, linear from the threshold.
@export var rain_extinguish_per_second: float = 0.8
