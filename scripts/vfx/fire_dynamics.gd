class_name FireDynamics
extends RefCounted

# The SIM math for the wildfire: how a fire's intensity grows, how fast it eats
# its tile's fuel, how likely it is to spread, and how many flame quads it draws.
# FireManager (the autoload) owns the per-cell state and calls into here every
# tick, passing the FireProfile that holds the numbers; this file is nothing but pure,
# side-effect-free functions, as FireBlobTuning is for the shader mapping.
#
# Split out for the same reason FireBlobTuning is: this is where the SPEC lives
# ("a fire grows on its own from kindling", "it can't spread below intensity 0.2",
# "grass burns faster the hotter the fire"), and it is the only part of the fire
# that can be unit-tested. See tests/test_fire_dynamics.gd.
#
# The old model (isolated_cap + a burning-neighbour ceiling) is gone: intensity is
# no longer capped for a lone fire. A fire grows individually, and it spreads
# BECAUSE it grew — the runaway comes from the population, not from a per-fire
# ceiling. See FireManager for the integration.

# --- Flame count --------------------------------------------------------------

# Max scattered flame quads a single cell draws, at full intensity. Kept low: the
# blob shader is fill-heavy and scattered extras overlap the primary, so most of
# the extra fill is redundant overdraw. Raise only if benchmark_fire.gd shows the
# look is worth it. flame_count TRACKS current intensity (it may shrink), so this
# is a peak, not a running cost.
const MAX_FLAMES_PER_CELL: int = 2


## Fire intensity in [0, 1] from its age (seconds since ignition), how much of its
## tile's fuel remains (fuel_frac in [0, 1]), and this fire's own ceiling
## (max_intensity in [0, 1], rolled once at ignition). Rises from 0 over
## ramp_seconds, sits near max_intensity while fuel is plentiful, and dies back
## toward ember_intensity*max_intensity as the last ember_fuel_fraction of fuel burns.
## No neighbour term — a lone fire grows too. Scaling (not clamping) the whole
## envelope keeps the ember floor below the ceiling even for a low-ceiling fire.
static func intensity(profile: FireProfile, age: float, fuel_frac: float,
		max_intensity: float = 1.0) -> float:
	var ramp: float = clampf(age / profile.ramp_seconds, 0.0, 1.0)
	var ember: float = smoothstep(0.0, profile.ember_fuel_fraction,
			clampf(fuel_frac, 0.0, 1.0))
	return clampf(max_intensity, 0.0, 1.0) * ramp \
			* lerpf(profile.ember_intensity, 1.0, ember)


## Fuel consumed this frame. Proportional to intensity, so kindling barely touches
## the grass and a raging fire clears it fast — this is what makes the grass "burn
## slowly by the fire as it progresses".
static func fuel_consumed(profile: FireProfile, fire_intensity: float, dt: float) -> float:
	return maxf(fire_intensity, 0.0) * profile.fuel_burn_per_second * dt


## Per-neighbour spread chance this frame, in [0, 1). Zero below spread_min; above
## it, ramps as the square of the normalised over-threshold intensity so it is
## gentle near the gate and aggressive when hot. `rain_mult` (0..1) is FireManager's
## rain damping.
static func spread_probability(profile: FireProfile, fire_intensity: float, dt: float,
		rain_mult: float) -> float:
	var gate: float = profile.spread_min
	if fire_intensity < gate:
		return 0.0
	var s: float = clampf((fire_intensity - gate) / (1.0 - gate), 0.0, 1.0)
	return profile.spread_rate * s * s * dt * rain_mult


## How many scattered flame quads a cell at this intensity should draw (>=1).
## Tracks current intensity and is allowed to fall — a flame dropping out as a
## fire calms reads fine, and holding peak-count quads through the long ember tail
## would waste fill.
static func flame_count(fire_intensity: float) -> int:
	return clampi(1 + int(floor(clampf(fire_intensity, 0.0, 1.0) * float(MAX_FLAMES_PER_CELL))),
			1, MAX_FLAMES_PER_CELL)
