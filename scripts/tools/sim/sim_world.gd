class_name SimWorld
extends Node

## The balance simulator's headless world: real TerrainGenerator output
## painted into a REAL TileMapLayer stack (fire's fuel set only exists on
## painted layers — biome fallback + cliff/skirt overpaint aren't in the raw
## TerrainGrid), walked by a real Pathfinder, populated by ObjectPainter.
## Mirrors ProceduralWorld.regenerate() minus player/visuals/async.
##
## A Node (not RefCounted) so the layer stack, pathfinder and object parent
## are owned children — freeing the SimWorld frees the world. Built once per
## process; regenerate() clears and repaints per run (the expensive part is
## the paint, not node churn — measured in benchmark_sim_world.gd).
##
## Object placement goes through ObjectPainter.begin_populate(), the call
## ProceduralWorld makes, so rock layouts match the game cell for cell at the
## same seed.

const TILE_SET_PATH: String = "res://resources/tiles/base_tileset.tres"
# Mirrors procedural_base.tscn: Ground0..Ground16 (altitudes 0..32) walkable,
# cliff skirt at -2..-8 paint-only (absent from pathfinder wiring).
const GROUND_TOP_ALTITUDE: int = 32
const CLIFF_ALTITUDES: Array[int] = [-2, -4, -6, -8]

var ground_layers: Array[TileMapLayer] = []
var layers_by_altitude: Dictionary = {}
var pathfinder: Pathfinder = null
## Parent for ObjectPainter-spawned occupants (rocks).
var object_parent: Node2D = null
var tile_set: TileSet = null
## The abstract grid of the last regenerate (biomes, water, altitude).
var grid: TerrainGrid = null
## The player-spawn cell the game would have picked for this seed.
var spawn_cell: Vector2i = Vector2i(-1, -1)


func _ready() -> void:
	tile_set = load(TILE_SET_PATH)
	for alt in range(0, GROUND_TOP_ALTITUDE + 1, 2):
		var l := _make_layer(alt)
		ground_layers.append(l)
		layers_by_altitude[alt] = l
	for alt in CLIFF_ALTITUDES:
		layers_by_altitude[alt] = _make_layer(alt)

	object_parent = Node2D.new()
	object_parent.name = "Objects"
	add_child(object_parent)

	pathfinder = Pathfinder.new()
	pathfinder.name = "SimPathfinder"
	pathfinder.tile_map_layers = ground_layers
	# _ready runs rebuild on the still-empty layers (harmless error print is
	# suppressed by giving it layers first; bounds set per run).
	add_child(pathfinder)



## Generate + paint + rebuild + populate for `params` (seed already set by the
## caller). Deterministic per params.seed, including object placement. `ecosystem`
## pins the flora like ProceduralWorld.ecosystem_override; null draws it from the seed.
func regenerate(params: TerrainGenerationParams, ecosystem: EcosystemProfile = null) -> void:
	# Free last run's occupants NOW, not via ObjectPainter's queue_free: a
	# single-frame sim never flushes the deletion queue, so survivors would
	# re-register onto the fresh TileGrid from their graph_changed handlers
	# (rock.gd / frailejon.gd) at rebuild() below, blocking cells and
	# displacing this run's placement — making the run depend on what ran
	# before it in the process.
	for child: Node in object_parent.get_children():
		object_parent.remove_child(child)
		child.free()

	for alt_key in layers_by_altitude:
		(layers_by_altitude[alt_key] as TileMapLayer).clear()

	grid = TerrainGenerator.generate(params)
	TerrainPainter.paint(grid, layers_by_altitude, tile_set, params)

	# Clip the walkable grid to the playable disc — the south-cliff skirt
	# paints synthetic coords into the same ground layers past the edge.
	pathfinder.bounds_clip = Rect2i(0, 0, params.width, params.height)
	pathfinder.rebuild()

	# Same call as the game, so rocks, plants and the spawn match it per seed. AFTER
	# rebuild, so the fresh TileGrid exists for occupant registration.
	var spawn_ctx := ObjectPainter.begin_populate(
			grid, object_parent, pathfinder, params.seed, ecosystem)
	spawn_cell = spawn_ctx.get("spawn_cell", Vector2i(-1, -1))
	if not spawn_ctx.is_empty():
		while not ObjectPainter.spawn_step(spawn_ctx, 0x7FFFFFFF):
			pass


## Per-source painted-cell census inside the playable bounds — the simulator's
## ground truth for "how much grass exists" and the parity probe against the
## game's paint path. {source_id: count}.
func cell_census() -> Dictionary:
	var out: Dictionary = {}
	var bounds := Rect2i(0, 0, grid.width, grid.height)
	for l in ground_layers:
		for cell: Vector2i in l.get_used_cells():
			if not bounds.has_point(cell):
				continue
			var src: int = l.get_cell_source_id(cell)
			out[src] = int(out.get(src, 0)) + 1
	return out


## Cell-for-cell paint map inside the playable bounds:
## (cell.x, cell.y, layer_altitude) -> [source_id, atlas_coords]. The parity
## probe against the game's paint path. A per-source census can't see a
## variant swap or a one-layer shift (the totals net out); this can. Keyed by
## cell AND altitude because a cliff column paints the same cell on several
## layers — a plain cell key would keep only the last layer's entry.
func cell_map() -> Dictionary:
	return cell_map_of(ground_layers, grid.width, grid.height)


static func cell_map_of(layers: Array, w: int, h: int) -> Dictionary:
	var out: Dictionary = {}
	var bounds := Rect2i(0, 0, w, h)
	for l in layers:
		var layer := l as TileMapLayer
		if layer == null:
			continue
		var alt: int = int(layer.get_meta("altitude"))
		for cell: Vector2i in layer.get_used_cells():
			if bounds.has_point(cell):
				out[Vector3i(cell.x, cell.y, alt)] = [
						layer.get_cell_source_id(cell),
						layer.get_cell_atlas_coords(cell)]
	return out


func _make_layer(alt: int) -> TileMapLayer:
	var l := TileMapLayer.new()
	l.name = "SimGround_%s" % str(alt).replace("-", "n")
	l.tile_set = tile_set
	l.set_meta("altitude", alt)
	add_child(l)
	return l
