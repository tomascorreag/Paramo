class_name Traversal
extends WorldOccupant

# ============================================================================
# Traversal (base class)
# ============================================================================
#
# Shared base for player-built traversal structures (bridges, ladders, fences).
# A Traversal is a thin logic/scene wrapper around a set of tiles painted on
# the shared Structures TileMapLayers via StructurePlacer. The tiles are what
# the player sees and, for a bridge, walks on — the node holds no collision and
# draws nothing. It exists to (a) own the lifecycle of its painted cells,
# (b) hold per-instance state, (c) claim its cells on TileGrid (WorldOccupant)
# so other systems can query "what's at this cell" through one path.
#
# A subclass's `build()` paints through `_paint_plan` (or `_record`s each cell
# it paints itself), so `despawn()` can erase them later, and calls
# `claim_cells()` after any pathfinder rebuild.
#
# Occupancy semantics: a traversal is walkable unless it says otherwise (Fence)
# — bridges and ladders exist precisely TO add walkability. The claim is for
# uniqueness, so two structures don't both root on one cell. occupant_kind()
# lets downstream code filter (occupants_of_kind(&"bridge_deck")).
#
# ============================================================================


# Each element: { "cell": Vector2i, "altitude": int }
var _painted: Array[Dictionary] = []

# Handed over by each subclass's static configure().
var _placer: StructurePlacer


# Subclasses must override and paint their tiles via `_placer`. Returns true on
# success; false when the traversal couldn't be built (invalid geometry,
# missing layers, etc.), in which case nothing is left painted or claimed and
# the caller frees the node.
func build() -> bool:
	push_error("Traversal.build() must be overridden by subclass.")
	return false


# Erase every painted tile this traversal owns, give its cells up, then free.
# The claim goes first, so a rebuild before the deferred free cannot re-claim.
# Caller is responsible for updating the pathfinder afterwards.
func despawn(placer: StructurePlacer) -> void:
	release_cells()
	_erase_painted(placer)
	queue_free()


func painted_cells() -> Array[Dictionary]:
	return _painted.duplicate()


# Do this traversal's tiles change WALKABILITY, or are they only a picture?
#
# It decides what a build or a removal has to do to the pathfinder, and the two
# answers differ by 18.7 ms — the cost of Pathfinder.rebuild() re-ingesting every
# layer of every cell:
#
#   true   the painted tiles ARE terrain (a bridge deck is ground you stand on),
#          so the grid must be rebuilt from the layers to see them.
#   false  the tiles are decorative and listed in TileGrid._DECORATIVE (fences,
#          ladders); the traversal's whole effect is its occupant claim plus any
#          traversal edge, both of which are live on the CURRENT grid the moment
#          they are set. Nothing to re-ingest — the graph only needs announcing,
#          via Pathfinder.notify_graph_changed().
#
# Defaults to TRUE, the SLOW answer, deliberately. The two failure modes are not
# symmetric: a decorative traversal that forgets to override pays 18.7 ms and is
# correct, while a terrain-painting one that forgets pays nothing and leaves its
# deck standing there un-walkable — a bridge you can see and cannot cross. Opt
# into the fast path per subclass, having checked that its tiles are in
# TileGrid._DECORATIVE.
func changes_terrain() -> bool:
	return true


# Cells this traversal CLAIMS on TileGrid, and stands on for the purposes of
# "can the player remove me without being stranded?". Default: every painted
# cell. Overridden where a cell is part of the traversal without being painted
# (Ladder's landing) or before it is (Fence).
func occupied_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for entry in _painted:
		out.append(entry["cell"])
	return out


func is_built() -> bool:
	return true


func occupies_cell(cell: Vector2i) -> bool:
	return occupied_cells().has(cell)


# --- Building blocks for build() --------------------------------------------

func _is_configured() -> bool:
	if _placer != null and _pathfinder != null:
		return true
	push_error("%s: build() before configure()." % occupant_kind())
	return false


func _record(cell: Vector2i, altitude: int) -> void:
	_painted.append({"cell": cell, "altitude": altitude})


# Paint every { cell, kind, altitude } of `plan`, or none of them.
func _paint_plan(plan: Array[Dictionary]) -> bool:
	for entry in plan:
		if not _placer.paint(entry["cell"], entry["kind"], entry["altitude"]):
			_erase_painted(_placer)
			push_warning("%s: a tile failed to paint — rolled back." % occupant_kind())
			return false
		_record(entry["cell"], entry["altitude"])
	return true


func _erase_painted(placer: StructurePlacer) -> void:
	for p in _painted:
		placer.erase(p["cell"], p["altitude"])
		SpawnFlash.drop(placer.layer_for(int(p["altitude"])), p["cell"])
	_painted.clear()


# Nothing is drawn from this node, but it gives future audio or effects a
# sensible place to hang.
func _stand_at(cell: Vector2i, altitude: int) -> void:
	global_position = _pathfinder.cell_to_world(cell) \
		+ Vector2(0.0, -altitude * Pathfinder.HALF_STEP_PX)


# --- Shared geometry (pure) -------------------------------------------------

# One of Vector2i(±1, 0) or Vector2i(0, ±1) when from->to is a straight cardinal
# line; Vector2i.ZERO otherwise (same cell or a true diagonal).
static func _step_direction(from: Vector2i, to: Vector2i) -> Vector2i:
	var d := to - from
	return Vector2i.ZERO if d.x != 0 and d.y != 0 else d.sign()


# The nearest cell `accepts(cell) -> bool` says yes to along each cardinal,
# looking `first`..`last` steps out. Up to four, one per direction.
static func _nearest_per_cardinal(
	origin: Vector2i, first: int, last: int, accepts: Callable
) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for dir: Vector2i in [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]:
		for step in range(first, last + 1):
			if accepts.call(origin + dir * step):
				out.append(origin + dir * step)
				break
	return out


# The name of a subclass's Result value, for logs and warnings.
static func _name_in(results: Dictionary, r: int) -> String:
	var found: Variant = results.find_key(r)
	return found if found != null else "UNKNOWN"
