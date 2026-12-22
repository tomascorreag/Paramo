class_name ShippingMap
extends RefCounted

## The mountain the game ships, for every tool that says something about it: the
## balance sim, the invariant sweep, the cell dump. Before this each kept its own
## copy of level1's settings and they drifted; the sim used none at all and ran on
## TerrainGenerationParams' defaults, a lower mountain with 45x the fires.
##
## Paths rather than a read of level1.tscn, because loading that scene compiles
## scripts that name autoloads, which a tool running from _init cannot do.
## tests/test_shipping_map.gd fails if these stop matching the scene.

const SCENE := "res://scenes/maps/level1.tscn"
const PARAMS_PATH := "res://resources/terrain/procedural_test_1.tres"
const ECOSYSTEM := &"chingaza"


static func params(run_seed: int) -> TerrainGenerationParams:
	var out := (load(PARAMS_PATH) as TerrainGenerationParams).duplicate(true) as TerrainGenerationParams
	out.seed = run_seed
	return out


## Pass it to ObjectPainter: a null profile draws an ecosystem from the seed instead.
static func ecosystem() -> EcosystemProfile:
	return ObjectPainter.profile_by_id(ECOSYSTEM)
