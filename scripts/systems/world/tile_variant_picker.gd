class_name TileVariantPicker
extends RefCounted

## Which of several painted variants of one tile kind a cell gets, for one paint
## pass (TerrainPainter).
##
## Any kind with 2+ painted variants on a ground biome source (grass, dirt, rock,
## snow) is randomized. Only grass FULL_CUBE has several today; painting a second
## variant on any source is a data change, no code. Water is excluded: its tile is
## decided by the shore mask and the flow, and randomizing it would break the
## flow-coherent art.
##
## Deterministic per seed, and ORDER-DEPENDENT: a surface cell is pulled toward the
## variants its already-painted neighbours took, so the painter's row-by-row order
## is part of the result.

# Per-variant custom-data layers; what each means is on _build_variant_table.
const _PA_LAYER: String = "preferred_altitude"
const _PD_LAYER: String = "preferred_density"
const _SW_LAYER: String = "selection_weight"
const _SIGMA_ALT: float = 3.0
# Floor on per-variant weight. Tiny — purely a divide-by-zero / fully-zero
# safety net for the cumulative-weight roll. Per-variant variation comes from
# `selection_weight` (multiplier) and per-biome `noise_strength` (lerp on the
# roll); a larger floor here would re-introduce visible noise at high mismatch
# (the old 0.05 value made variants with sw>1 appear ~5–10% at altitudes far
# from their pa, defeating the gaussian).
const _EPSILON: float = 1e-6
# Clumping multiplier on the neighbor-density pull. Each already-painted face
# neighbor contributes its variant's pd to `pull` (range [0, 4]). The variant's
# clumping factor is `1 + _CLUMP_GAIN * pull * v.pd`. With gain=1, a pd=1
# variant fully surrounded by pd=1 neighbors gets a 5x score boost relative to
# a pd=0 candidate at the same cell. Tunable; per-biome exposure can come
# later if needed.
const _CLUMP_GAIN: float = 1.0

var _seed: int
## source id -> {tile_kind -> [{coord, pa, pd, sw}, ...]}, kinds with 2+ variants only.
var _variants: Dictionary[int, Dictionary] = {}
## TerrainCell.Biome -> {noise, strength}. A biome with no strength is absent, and
## its roll is the uniform hash.
var _biome_noise: Dictionary[int, Dictionary] = {}
## TerrainCell.Biome -> {pos -> pd of the variant painted there}. Per biome, so a
## rock cell does not influence the grass beside it.
var _painted_pd: Dictionary = {}


## `indices` holds a TileKindIndex per source id.
func _init(indices: Dictionary[int, TileKindIndex], params: TerrainGenerationParams) -> void:
	_seed = params.seed
	_biome_noise = _build_biome_noise(params)
	for src: int in [TileSlots.SOURCE_GRASS, TileSlots.SOURCE_DIRT, TileSlots.SOURCE_ROCK, TileSlots.SOURCE_SNOW]:
		_variants[src] = _build_variants_by_kind(indices[src])


## The atlas coord for a SURFACE tile of `kind` on source `src`: `fallback` when
## there is nothing to choose between. Clumps with its painted neighbours, and is
## remembered for the ones still to come.
func pick_surface(src: int, kind: StringName, fallback: Vector2i, altitude: int,
		pos: Vector2i, biome: int) -> Vector2i:
	var variants: Array = _variants[src].get(kind, [])
	if variants.is_empty():
		return fallback
	var painted: Dictionary = _painted_pd.get_or_add(biome, {})
	var picked: Dictionary = _roll(variants, altitude, pos, biome, _pull(painted, pos))
	painted[pos] = float(picked.get("pd", 0.0))
	return picked.get("coord", fallback)


## The same for one tile of a vertical stack behind a cliff. Those have no
## horizontal neighbours worth clumping with, and must not pull the surface.
func pick_stacked(src: int, kind: StringName, fallback: Vector2i, altitude: int,
		pos: Vector2i, biome: int) -> Vector2i:
	var variants: Array = _variants[src].get(kind, [])
	if variants.is_empty():
		return fallback
	return _roll(variants, altitude, pos, biome, 0.0).get("coord", fallback)


# Neighbours with pd <= 0 don't contribute (their clumping is "off").
static func _pull(painted: Dictionary, pos: Vector2i) -> float:
	var pull: float = 0.0
	for d: Vector2i in DiamondCompass.FACE_DIRS:
		pull += maxf(float(painted.get(pos + d, 0.0)), 0.0)
	return pull


# Weighted variant pick.
#
# Per-variant score builds multiplicatively from three optional terms; each
# term is dropped (treated as 1.0) when its source attribute is <= 0:
#
#   w = pa_term * sw_term * clump_term + EPSILON
#
#   pa_term    = exp(-(cell_alt - v.pa)^2 / (2σ^2))   if v.pa > 0, else 1.0
#   sw_term    = v.sw                                  if v.sw > 0, else 1.0
#   clump_term = 1 + _CLUMP_GAIN * pull * v.pd         if v.pd > 0, else 1.0
#
# Variants with v.sw < 0 are excluded from the candidate set up front and
# never contribute weight, so they cannot be sampled.
#
# `pull` is the sum of pd values across the cell's already-painted face
# neighbors, with neighbors whose pd <= 0 excluded. Range [0, 4]; see _pull.
#
# Roll is hash([x, y, altitude, seed]) → uniform [0, 1]. When the cell's
# biome supplies a noise field (_biome_noise), the roll is
# `lerp(hash, noise_sample, strength)` — strength=0 keeps uniform, strength=1
# is fully spatially coherent (large same-variant patches at noise frequency).
#
# EPSILON (1e-6) is purely a divide-by-zero safety net for the cumulative
# roll; it is not a randomness source.
#
# Returns the chosen entry, or {} when every variant is excluded.
func _roll(variants: Array, altitude: int, pos: Vector2i, biome: int, pull: float) -> Dictionary:
	var weights: Array[float] = []
	var candidates: Array = []
	var total: float = 0.0
	for v in variants:
		var sw: float = float(v["sw"])
		if sw < 0.0:
			continue
		var w: float = 1.0
		var pa: float = float(v["pa"])
		if pa > 0.0:
			var ad: float = float(altitude) - pa
			w *= exp(- (ad * ad) / (2.0 * _SIGMA_ALT * _SIGMA_ALT))
		if sw > 0.0:
			w *= sw
		var pd: float = float(v["pd"])
		if pd > 0.0:
			w *= 1.0 + _CLUMP_GAIN * pull * pd
		w += _EPSILON
		weights.append(w)
		candidates.append(v)
		total += w
	if candidates.is_empty():
		return {}
	# hash() on a typed array is stable in Godot 4.6.
	var h: int = hash([pos.x, pos.y, altitude, _seed]) & 0x7FFFFFFF
	var u01: float = float(h) / float(0x7FFFFFFF)
	if _biome_noise.has(biome):
		var nb: Dictionary = _biome_noise[biome]
		var noise: FastNoiseLite = nb["noise"]
		var strength: float = clampf(float(nb["strength"]), 0.0, 1.0)
		# get_noise_2d returns roughly [-1, 1]; rescale to [0, 1].
		var nval: float = (noise.get_noise_2d(float(pos.x), float(pos.y)) + 1.0) * 0.5
		u01 = lerpf(u01, nval, strength)
	var roll: float = u01 * total
	var acc: float = 0.0
	for i in weights.size():
		acc += weights[i]
		if roll <= acc:
			return candidates[i]
	return candidates.back()


# Builds the per-kind variant table for a single source. Each entry maps a
# tile_kind that has 2+ painted variants to its `_build_variant_table` array.
# Single-variant kinds are omitted (the picker would reduce to fallback).
static func _build_variants_by_kind(idx: TileKindIndex) -> Dictionary[StringName, Array]:
	var out: Dictionary[StringName, Array] = {}
	for kind in idx.all_painted_names():
		var table: Array = _build_variant_table(idx, kind)
		if table.size() >= 2:
			out[kind] = table
	return out


# Builds [{coord, pa, pd, sw}, …] from every painted variant of `kind` on `idx`.
# Reads preferred_altitude / preferred_density / selection_weight custom_data per
# variant; absent layers default to 0.0 (which the picker treats as "skip this
# term" — see field semantics below).
#
# Field semantics (interpreted by `_roll`):
#   ANY ATTRIBUTE <= 0 IS IGNORED for that variant — its term is dropped from
#   the score (treated as multiplicative identity 1.0). This applies uniformly
#   to all three attributes; the inspector default of 0.0 thus means "no
#   preference along this axis" and a designer never has to author a sentinel
#   value to opt out.
#
#   - pa (preferred_altitude, half-steps): when > 0, gaussian center on the
#     cell's altitude axis (closer to pa → higher weight). When <= 0, altitude
#     is ignored and the variant is equally available at any altitude.
#   - pd (preferred_density, [0, 1] when used): clumping affinity. When > 0,
#     painted neighbors with pd>0 contribute their pd to a `pull` sum; the
#     candidate's score is multiplied by `1 + _CLUMP_GAIN * pull * pd`.
#     When <= 0, the candidate gets no clumping factor AND when painted as a
#     neighbor it doesn't contribute to other cells' pull.
#   - sw (selection_weight): per-variant frequency multiplier. When > 0, used
#     as-is. When == 0, dropped from the score (treated as 1.0). When < 0, the
#     variant is excluded entirely — never sampled, regardless of other terms.
static func _build_variant_table(idx: TileKindIndex, kind: StringName) -> Array:
	var out: Array = []
	for coord in idx.coords_for(kind):
		var pa_v: Variant = idx.get_attr(coord, _PA_LAYER)
		var pd_v: Variant = idx.get_attr(coord, _PD_LAYER)
		var sw_v: Variant = idx.get_attr(coord, _SW_LAYER)
		# Store raw values; the picker is responsible for the "<=0 → ignore"
		# logic so the rule is in one place and consistent across attributes.
		out.append({
			"coord": coord,
			"pa": float(pa_v) if pa_v != null else 0.0,
			"pd": float(pd_v) if pd_v != null else 0.0,
			"sw": float(sw_v) if sw_v != null else 0.0,
		})
	return out


# Builds the per-biome variant-selection noise lookup. Returns a dict keyed by
# TerrainCell.Biome int → {"noise": FastNoiseLite, "strength": float}. Bands
# with strength <= 0 are omitted so the picker takes the cheap legacy path.
# Each biome gets its own decorrelated stream (seed XOR per-biome offset) so
# two biomes with the same frequency don't paint identical patterns.
#
# When multiple bands list the same biome (allowed: designer can split GRASS
# into multiple altitude ranges), the LAST entry's settings win — iteration
# order matches `params.biome_bands` array order.
static func _build_biome_noise(params: TerrainGenerationParams) -> Dictionary[int, Dictionary]:
	var out: Dictionary[int, Dictionary] = {}
	for band: TerrainBiomeBand in params.biome_bands:
		if band == null:
			continue
		if band.noise_strength <= 0.0:
			out.erase(band.biome)
			continue
		var n := FastNoiseLite.new()
		n.seed = params.seed ^ (0x4B10E001 + band.biome * 17)
		n.frequency = band.noise_frequency
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		out[band.biome] = {"noise": n, "strength": band.noise_strength}
	return out
