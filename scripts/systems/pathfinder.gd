class_name Pathfinder
extends Node

# ============================================================================
# Pathfinder
# ============================================================================
#
# Scene-level pathfinding service for an isometric tile world. Runs a custom
# A* over the 4-neighbor grid exposed by TileGrid, and exposes cell/world
# coord helpers plus click-to-cell resolution for painted iso layers.
#
# Search state is one per CELL. It used to carry the incoming direction as well,
# to charge a per-turn penalty so that the straightest of the equally-short
# routes won; that was dropped for the 3.4x it cost (see find_path).
#
# Two additional per-step costs layer on top of the base 1.0:
#   - RAMP PENALTY: each half-step of elevation change when stepping onto a
#     ramp (SLOPE_*, STAIR_*, HALF_*) adds _RAMP_PENALTY_PER_STEP. Sub-step
#     so ramps remain traversable — they only lose to flat routes of equal
#     or near-equal length.
#   - OBJECT PENALTY: contributed by two sources, summed. (a) The legacy
#     `_cell_penalties` dict — set_cell_penalty/clear_cell_penalty — which
#     external systems write into. (b) The occupant registered on the
#     CellData (set_occupant on TileGrid): if it exposes `walk_penalty()`
#     the value is folded in. Frailejones use the occupant path; rocks
#     don't use either (they block via blocks_movement(), not penalty).
#     Unbounded; a small value nudges, a value above ~1.0 forces detours.
#
# Setup in the editor:
#   1. Add a Pathfinder node as a child of the scene root.
#   2. Drag every walkable-relevant TileMapLayer into `tile_map_layers`.
#      Paint order matters for click resolution: later entries are "on top"
#      (checked first by resolve_click).
#   3. Call `rebuild()` if you change tile data after scene ready.
#
# The Pathfinder joins group "pathfinder" on _enter_tree() so other nodes (the
# player, threats, UI) can locate it without exported refs:
#
#     var pf := get_tree().get_first_node_in_group("pathfinder") as Pathfinder
#
# This class has NO dependency on the concept of "a player." Any agent can
# query it. Input handling lives in ClickToMoveController, not here.
#
# ============================================================================


const GROUP_NAME: StringName = &"pathfinder"

# Half-step pixel height. One half-step = 8 px, two half-steps = 16 px = one
# FULL_CUBE.
const HALF_STEP_PX: float = 8.0

# Extra cost charged per half-step of elevation change when stepping onto a
# ramp cell. Full stairs/slopes (ramp_size 2) cost 2x this; half variants
# (ramp_size 1) cost 1x. Kept sub-step so ramps never force a detour when
# they're strictly on the shortest route — only tie-breaking flat-vs-ramp
# cases flip.
const _RAMP_PENALTY_PER_STEP: float = 0.15

# Constant pixel offset from a cell's `map_to_local()` origin to the visual
# center of its walkable top surface at altitude 0. This compensates for the
# difference between where Godot considers a tile's "origin" and where the
# painted art actually shows the walkable ground. Calibrated empirically in
# Phase 2 after running the test scene with the debug overlay.
const VISUAL_SURFACE_OFFSET: Vector2 = Vector2(0, 0)

# Return value for resolve_click when nothing walkable is under the cursor.
const NO_CELL: Vector2i = Vector2i(0x7FFFFFFF, 0x7FFFFFFF)


@export var tile_map_layers: Array[TileMapLayer] = []
@export var debug_logging: bool = false

# Optional clip rect applied to the walkable grid. When non-empty, the build
# pass intersects the union of layer used_rects with this rect. Procedural
# maps set this to the grid dimensions before rebuild so that visual-only
# cells painted outside the playable disc (e.g., south-cliff skirts) don't
# expand walkability bounds. Empty (default) = no clipping, original behavior.
var bounds_clip: Rect2i = Rect2i()


# Emitted whenever the traversable graph changes shape: a fresh rebuild(), or
# a traversal edge added/removed. Cost-only changes (set_cell_penalty) do NOT
# emit — they don't alter reachability. Listeners that cache reachable sets
# (UXOverlay) subscribe to invalidate; listeners that recompute paths on
# demand (ClickToMoveController) can ignore it.
signal graph_changed

# A fresh TileGrid replaced the old one, so every occupant claim is gone. This is
# what every occupant (plants, rocks, traversals, camera traps) re-registers on:
# hanging hundreds of them off graph_changed cost 0.59 ms per signal, and a fence
# run emits one per tile.
# Emitted BEFORE graph_changed, so its listeners see the claims back in place.
# It does NOT mean a new world: a bridge rebuilds too. For that, listen to
# ProceduralWorld.grid_generated.
signal grid_rebuilt


const _NEIGHBOR_DIRS: Array[Vector2i] = [
	Vector2i( 1,  0),
	Vector2i(-1,  0),
	Vector2i( 0,  1),
	Vector2i( 0, -1),
]

var _grid: TileGrid

# Per-cell additional enter cost contributed by objects (plants, structures).
# Cleared only via clear_cell_penalty — rebuild() intentionally leaves it
# intact because the objects that registered entries still exist in the world.
var _cell_penalties: Dictionary[Vector2i, float] = {}

# Traversal edges registered by Ladder (and future traversals) that bypass the
# shape-based altitude check in TileGrid.can_transition. Stored here (not on
# the grid) only so rebuild() can re-apply them to the freshly-built TileGrid.
# Runtime lookups delegate to TileGrid.has_traversal_edge (dict-of-dicts, O(1)).
# Keyed by a normalized (low, high) pair StringName so add/remove/has are
# order-independent.
var _traversal_edges: Dictionary[StringName, Array] = {}

# One-entry cache for reachable_from(): the last anchor queried and its BFS
# result. Both the hover reticle and the tile action controller anchor on the
# player's current cell, so they share hits. Invalidated on graph_changed (see
# _ready) and whenever a different anchor is requested.
var _reach_anchor: Vector2i = NO_CELL
var _reach_cache: Dictionary[Vector2i, bool] = {}

# ----------------------------------------------------------------------------
# Resolved-edge cache
# ----------------------------------------------------------------------------
#
# cell -> a flat [neighbor, cost, ...] pair list: every legal exit from that cell
# with its total cost (step cost + the destination's enter cost), resolved once
# and reused by every search until the graph changes.
#
# WHY: the search's inner loop used to re-derive all of that per EDGE, and
# can_transition alone allocates two Array[int]s (_edge_altitudes) and re-runs
# is_walkable on both endpoints — which is_walkable had already been asked
# directly a line earlier. MEASURED on level1 (686 reachable cells), over the
# entry->goal legs a visitor builds at spawn: 27.8 ms mean / 95.9 ms worst per
# path, i.e. one dropped frame per visitor spawned and a ~600 ms freeze when the
# park closes and the whole crowd routes home at once. With the table: 5.3 ms /
# 19.9 ms. The expansion COUNT is unchanged (~480) — this is purely the cost of
# an expansion, which is why it is a pure speed change and not a behaviour one.
#
# Populated LAZILY, per cell, on first visit. Building it eagerly for the whole
# grid measured 49.7 ms, and graph_changed fires once per TILE of a fence run —
# so an eager build would trade a spawn hitch for a placement hitch. Lazily, a
# cell costs exactly what it used to cost the first time a search touches it.
# Untyped so a miss can return null: a typed Dictionary[Vector2i, Array]
# cannot hold one, which forces has()+[] — two lookups on the hot path.
var _edge_cache: Dictionary = {}
# What the cache above was built against. `structure_version` covers everything
# the GRID owns (rebuild, occupants, traversal edges); the penalty counter
# covers what THIS node owns, since set_cell_penalty deliberately emits no
# signal.
var _edge_grid_version: int = -1
var _edge_penalty_version: int = 0
var _penalty_version: int = 0

# ----------------------------------------------------------------------------
# Connected components
# ----------------------------------------------------------------------------
#
# Which cells can reach which. Learned LAZILY and only as a by-product of work
# that was happening anyway — never computed on spec:
#   - compute_reachable_set floods a component by definition, so it registers
#     what it found;
#   - a FAILED find_path has already expanded every cell it could reach, so its
#     settled set IS the component of `from`.
#
# It buys two things. A search whose target is in another component returns []
# in O(1) instead of expanding the whole component to discover the obvious
# (measured: 3.1 ms, DEARER than a successful 40-step route at 2.0 ms — with no
# goal to stop at, A* runs to exhaustion). And compute_reachable_set becomes
# free for any anchor already seen, which is what UXOverlay asks for on every
# step the player takes.
#
# CORRECTNESS REQUIREMENT: the traversable graph must be UNDIRECTED, since one
# cell's reachable set is reused as every other member's. Verified exhaustively
# rather than assumed — profile_systems.gd walks every walkable cell and reports
# the asymmetric-edge count (0 on level1, 1233 cells). TileGrid.can_transition
# intersects the same two edge-altitude sets whichever way it is asked, ladder
# edges are registered both ways, and occupant blocking is per-cell. If a
# ONE-WAY traversal is ever added (a drop you can fall down but not climb), this
# cache is the thing it breaks.
var _component_of: Dictionary = {}          # cell -> index into _components
var _components: Array[Dictionary] = []     # index -> the whole cell set


func _enter_tree() -> void:
	# Join the group in _enter_tree (runs top-down before sibling _readys) so
	# any sibling that looks us up by group during _ready succeeds regardless
	# of sibling order in the scene. The graph itself is still built in
	# _ready — callers that need it must defer their first query.
	add_to_group(GROUP_NAME)


func _ready() -> void:
	rebuild()
	# Drop the reachable-set cache on any graph-shape change. One connection
	# covers every emit site (rebuild, traversal edge add/remove) and any future
	# emitter, so the cache can't serve a stale set after a ladder/bridge lands.
	graph_changed.connect(func() -> void: _reach_anchor = NO_CELL)


# ----------------------------------------------------------------------------
# Build / rebuild
# ----------------------------------------------------------------------------

func rebuild() -> void:
	if tile_map_layers.is_empty():
		push_error("Pathfinder: tile_map_layers is empty; wire layers in the inspector.")
		return

	_grid = TileGrid.new()
	_grid.build(tile_map_layers, bounds_clip)

	# Re-apply traversal edges that survived the rebuild (ladders, etc.).
	for pair in _traversal_edges.values():
		_grid.add_traversal_edge(pair[0], pair[1])

	if debug_logging:
		var walk_count := _grid.walkable_cells().size()
		print("Pathfinder: built grid with %d walkable cells." % walk_count)

	grid_rebuilt.emit()
	graph_changed.emit()


# ----------------------------------------------------------------------------
# Public queries
# ----------------------------------------------------------------------------

# Custom A* over the 4-neighbor grid. One state per CELL.
#
# It used to be one state per (cell, incoming_direction), so that a step which
# changed direction could be charged a 1e-4 penalty and the straightest of the
# many equally-short routes would win. That cost a 5x state space (4 arrival
# directions plus the start) for an effect worth nothing on route LENGTH:
# measured on level1 spawn legs, 480 expansions against 182, i.e. 5.1 ms against
# 1.5 ms per route. Dropped deliberately (2026-08-10) — the price is that on
# open ground a route may now staircase where it used to turn once, since ties
# among shortest paths fall to the heap's FIFO counter.
#
# If the staircase ever needs undoing, do NOT simply put the direction back: key
# on the incoming AXIS instead (2 states, not 4). A turn is an axis change, and
# the one case the axis cannot tell apart — a 180 degree reversal — steps back
# onto the cell just left at strictly higher g, so it is never on an optimal
# path anyway.
func find_path(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	if _grid == null:
		return []
	_validate_edge_cache()
	if not _grid.is_walkable(from) or not _grid.is_walkable(to):
		return []
	if from == to:
		var same: Array[Vector2i] = [from]
		return same
	# Known to be in different components: no route exists, and finding that out
	# by search means expanding every cell `from` can reach.
	var known: int = _component_of.get(from, -1)
	if known >= 0 and not _components[known].has(to):
		return []

	var g_score: Dictionary[Vector2i, float] = { from: 0.0 }
	var came_from: Dictionary[Vector2i, Vector2i] = {}

	# Open set entries: [f, tiebreak_counter, cell]. Min-heap on (f, counter);
	# the counter preserves FIFO order among equal-f entries. Stale entries (a
	# cell already settled at lower g) are filtered on pop via the g_score
	# re-check, since the heap doesn't support cheap delete.
	var open: Array = []
	var counter: int = 0
	_heap_push(open, [_heuristic(from, to), counter, from])

	while not open.is_empty():
		var cur: Array = _heap_pop(open)
		var cur_cell: Vector2i = cur[2]

		if cur_cell == to:
			return _reconstruct_path(came_from, to, from)

		var cur_g: float = g_score[cur_cell]

		# Flat [neighbor, cost] pairs — see _edges_for.
		var edges: Array = _edges_for(cur_cell)
		var e: int = 0
		while e < edges.size():
			var nb: Vector2i = edges[e]
			var tentative_g: float = cur_g + float(edges[e + 1])
			e += 2

			if g_score.has(nb) and tentative_g >= g_score[nb]:
				continue
			g_score[nb] = tentative_g
			came_from[nb] = cur_cell
			counter += 1
			_heap_push(open, [tentative_g + _heuristic(nb, to), counter, nb])

	# The heap emptied without reaching `to`, so everything `from` can reach was
	# pushed and popped: g_score's keys ARE its component. Bank it so the next
	# hopeless query is answered without repeating the scan.
	_register_component(g_score)
	return []


# ----------------------------------------------------------------------------
# Resolved edges
# ----------------------------------------------------------------------------

## Every legal exit from `cell`, as flat [neighbor, cost] pairs. `cost` is the
## step cost plus the DESTINATION's enter cost — both depend only on the edge,
## never on the route taken to reach it, which is what makes them cacheable at
## all.
##
## Flat pairs rather than an array of small arrays: this is read once per
## expansion per edge, and the nested version allocates an Array per edge at
## build time and pays a second index per read.
func _edges_for(cell: Vector2i) -> Array:
	var cached: Variant = _edge_cache.get(cell)
	if cached != null:
		return cached

	var out: Array = []
	for d in _NEIGHBOR_DIRS:
		var nb: Vector2i = cell + d
		if not _grid.is_walkable(nb):
			continue
		if not _grid.can_transition(cell, nb):
			continue
		# Ladder steps (traversal edges) cost one unit per half-step of altitude
		# climbed, so one full cube (2 half-steps) costs the same as 2 horizontal
		# tile steps. Scramble steps (a bare ledge, no ladder) cost double that —
		# 2 units per half-step — so A* prefers a ladder/ramp when one exists but
		# still scrambles when it's the only route. Normal/ramp steps stay at the
		# flat 1.0 (ramps lean on the small _cell_enter_cost tiebreaker instead).
		var step_cost: float = 1.0
		if _grid.has_traversal_edge(cell, nb):
			var alt_delta: float = absf(
				_grid.altitude_center(nb) - _grid.altitude_center(cell)
			)
			if alt_delta > step_cost:
				step_cost = alt_delta
		elif _grid.classify_step(cell, nb) == TileGrid.StepKind.SCRAMBLE:
			step_cost = 2.0 * absf(
				_grid.altitude_center(nb) - _grid.altitude_center(cell)
			)
		out.append(nb)
		out.append(step_cost + _cell_enter_cost(nb))
	_edge_cache[cell] = out
	return out


## Drop the resolved edges if anything they were derived from has moved. Called
## at the top of every query that reads them, so no call site has to remember —
## the counters are bumped inside the mutators themselves.
func _validate_edge_cache() -> void:
	var grid_version: int = _grid.structure_version if _grid != null else -1
	if grid_version == _edge_grid_version and _penalty_version == _edge_penalty_version:
		return
	_edge_grid_version = grid_version
	_edge_penalty_version = _penalty_version
	_edge_cache.clear()
	# Components depend on the TOPOLOGY only, so a penalty change need not drop
	# them — but penalty changes are rare and one invalidation path is easier to
	# reason about than two.
	_component_of.clear()
	_components.clear()


## Record `cells` (any dictionary keyed by cell) as one complete connected
## component. The caller must have a CLOSED set — a full flood fill or an
## exhausted search — never a partial one, or the O(1) "no route" answer above
## starts lying.
func _register_component(cells: Dictionary) -> void:
	if cells.is_empty():
		return
	var set: Dictionary[Vector2i, bool] = {}
	for c: Vector2i in cells:
		set[c] = true
	_register_component_set(set)


## As above, for a caller that already holds the set in its final form — it is
## stored BY REFERENCE, so compute_reachable_set hands out the very dictionary
## it cached rather than a copy of it.
func _register_component_set(set: Dictionary[Vector2i, bool]) -> void:
	if set.is_empty():
		return
	var idx: int = _components.size()
	for c: Vector2i in set:
		_component_of[c] = idx
	_components.append(set)


# ----------------------------------------------------------------------------
# Min-heap helpers (used by find_path's open set)
# ----------------------------------------------------------------------------
#
# Standard array-backed binary min-heap. Each item is `[f, counter, ...]`;
# we order by (f, counter) so equal-f entries pop in FIFO insertion order,
# matching the original linear-scan tiebreak. The heap doesn't support
# cheap delete-by-key, so callers filter stale entries on pop instead.
static func _heap_lt(a: Array, b: Array) -> bool:
	if a[0] < b[0]:
		return true
	if a[0] > b[0]:
		return false
	return a[1] < b[1]


static func _heap_push(heap: Array, item: Array) -> void:
	heap.append(item)
	var i: int = heap.size() - 1
	while i > 0:
		var parent: int = (i - 1) >> 1
		if not _heap_lt(heap[i], heap[parent]):
			break
		var tmp: Array = heap[parent]
		heap[parent] = heap[i]
		heap[i] = tmp
		i = parent


static func _heap_pop(heap: Array) -> Array:
	var top: Array = heap[0]
	var last: Array = heap.pop_back()
	if heap.is_empty():
		return top
	heap[0] = last
	var i: int = 0
	var n: int = heap.size()
	while true:
		var left: int = 2 * i + 1
		var right: int = 2 * i + 2
		var smallest: int = i
		if left < n and _heap_lt(heap[left], heap[smallest]):
			smallest = left
		if right < n and _heap_lt(heap[right], heap[smallest]):
			smallest = right
		if smallest == i:
			break
		var tmp: Array = heap[i]
		heap[i] = heap[smallest]
		heap[smallest] = tmp
		i = smallest
	return top


func is_walkable(cell: Vector2i) -> bool:
	if _grid == null:
		return false
	return _grid.is_walkable(cell)


# Terrain-only walkability — ignores occupant blocking (rocks). Passthrough to
# TileGrid.is_terrain_walkable for callers that resolve clicks / build the
# interaction accept predicate without reaching into the grid directly.
func is_terrain_walkable(cell: Vector2i) -> bool:
	if _grid == null:
		return false
	return _grid.is_terrain_walkable(cell)


# Flood-fill reachable set from `from` using the same traversal model as
# find_path (4-neighbor + can_transition + traversal edges, ramp/penalty
# rules ignored — reachability, not cost). Used by UI that needs to answer "is
# this cell reachable?" cheaply per hover (UXOverlay).
#
# A component already learned is returned DIRECTLY — the same shared dictionary,
# read-only by contract, exactly as reachable_from has always behaved. That is
# what makes this free for the caller that asks once per player step: the whole
# landmass is one component, so the player walking around inside it never
# invalidates the answer. A fill only happens on the first anchor in an unseen
# component, or after the graph changes.
func compute_reachable_set(from: Vector2i) -> Dictionary[Vector2i, bool]:
	var reachable: Dictionary[Vector2i, bool] = {}
	if _grid == null or not _grid.is_walkable(from):
		return reachable
	_validate_edge_cache()
	var known: int = _component_of.get(from, -1)
	if known >= 0:
		return _components[known]
	reachable[from] = true
	var queue: Array[Vector2i] = [from]
	var head: int = 0
	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		# The same resolved edges find_path walks. Reachability ignores cost, so
		# only the neighbor of each pair is read — but sharing the table means
		# the flood fill and the search can never disagree about which edges
		# exist, and the fill stops re-deriving edges the searches already paid
		# for.
		var edges: Array = _edges_for(cur)
		var e: int = 0
		while e < edges.size():
			var nb: Vector2i = edges[e]
			e += 2
			if reachable.has(nb):
				continue
			reachable[nb] = true
			queue.append(nb)
	return reachable


## Walk cost from `from` to every cell reachable within `max_cost`, over the
## same resolved edges (and costs) find_path uses. Reachability says a cell CAN
## be walked to; this says how far the walk is — a cell just across a river is
## reachable, and a whole detour away. Bounded, so a small `max_cost` never
## expands the rest of the map.
func walk_costs_from(from: Vector2i, max_cost: float) -> Dictionary[Vector2i, float]:
	var dist: Dictionary[Vector2i, float] = {}
	if _grid == null or not _grid.is_walkable(from):
		return dist
	_validate_edge_cache()
	dist[from] = 0.0
	var open: Array = []
	var counter: int = 0
	_heap_push(open, [0.0, counter, from])
	while not open.is_empty():
		var cur: Array = _heap_pop(open)
		var cell: Vector2i = cur[2]
		var g: float = cur[0]
		# Stale entry: the cell was settled at a lower cost after this was pushed.
		if g > dist[cell]:
			continue
		var edges: Array = _edges_for(cell)
		var e: int = 0
		while e < edges.size():
			var nb: Vector2i = edges[e]
			var ng: float = g + float(edges[e + 1])
			e += 2
			if ng > max_cost or (dist.has(nb) and ng >= dist[nb]):
				continue
			dist[nb] = ng
			counter += 1
			_heap_push(open, [ng, counter, nb])
	return dist


## Cached wrapper over compute_reachable_set. Recomputes only when `anchor`
## differs from the last query or the graph changed shape (graph_changed clears
## the anchor). Returns the shared cache dict — callers must treat it as
## read-only. Use this for per-frame hover / per-click availability queries;
## use compute_reachable_set directly for one-off anchors you won't repeat.
func reachable_from(anchor: Vector2i) -> Dictionary[Vector2i, bool]:
	if anchor != _reach_anchor:
		_reach_anchor = anchor
		_reach_cache = compute_reachable_set(anchor)
	return _reach_cache


## Shortest path (start included) from `from` to whichever of `goals` is nearest
## on foot; the earliest listed wins a tie. [] when none can be reached or `from`
## is the only one that can.
func shortest_path_to_any(from: Vector2i, goals: Array[Vector2i]) -> Array[Vector2i]:
	var best: Array[Vector2i] = []
	var reachable := reachable_from(from)
	for goal in goals:
		if not reachable.has(goal):
			continue
		var path := find_path(from, goal)
		if path.size() >= 2 and (best.is_empty() or path.size() < best.size()):
			best = path
	return best


func altitude_center(cell: Vector2i) -> float:
	if _grid == null:
		return 0.0
	return _grid.altitude_center(cell)


# Classify a step (TileGrid.StepKind) for movers that adjust per-step timing
# (Player). Delegates to TileGrid; returns FLAT when no grid is built.
func classify_step(from: Vector2i, to: Vector2i) -> int:
	if _grid == null:
		return TileGrid.StepKind.FLAT
	return _grid.classify_step(from, to)


func get_tile(cell: Vector2i) -> CellData:
	if _grid == null:
		return null
	return _grid.get_tile(cell)


func roughness_at(cell: Vector2i) -> float:
	if _grid == null:
		return 0.0
	return _grid.roughness_at(cell)


# Altitude deltas for the three iso cells along the shadow's taper. The
# shader's shadow stretches along screen-x (positive shadow_length = screen
# east, negative = screen west). The cells visually under that body are the
# iso diagonal screen-east (1, -1) or screen-west (-1, 1) — those cells sit
# on the same screen row as the player and overlap the shadow's narrow
# (~4 px) screen-y extent.
#
# We sample one cell per step (no flanks). Step N's cell = entity_cell +
# stride * N. Per-cell altitude = the highest visible tile in that column,
# scanned across ALL TileMapLayers (not just the merged "tallest walkable"
# the grid stores) — that's what the eye reads as the floor level. If it
# differs from the entity's own visible top, the shader cuts off at the
# near edge of that cell. Empty cells (no tile painted on any layer)
# contribute a sentinel large delta so the shadow ends at the void.
#
# Returns Vector3(d1, d2, d3); walking stops at the first non-zero step
# (further steps don't matter — the cutoff already lives at this step's
# near edge).
const _SHADOW_DELTA_BLOCKED: float = 99.0
const _SHADOW_DELTA_THRESHOLD: float = 0.25


func shadow_altitude_deltas(cell: Vector2i, shadow_dir_sign: int) -> Vector3:
	if _grid == null:
		return Vector3.ZERO
	var self_alt: float = highest_visible_top(cell)
	if is_nan(self_alt):
		return Vector3.ZERO
	var stride: Vector2i = (
		Vector2i(1, -1) if shadow_dir_sign >= 0 else Vector2i(-1, 1)
	)
	var deltas := Vector3.ZERO
	for n in range(1, 4):
		var c: Vector2i = cell + stride * n
		var step_delta: float = _shadow_cell_delta(c, self_alt)
		deltas[n - 1] = step_delta
		if absf(step_delta) > _SHADOW_DELTA_THRESHOLD:
			break
	return deltas


func _shadow_cell_delta(c: Vector2i, self_alt: float) -> float:
	var top: float = highest_visible_top(c)
	if is_nan(top):
		return _SHADOW_DELTA_BLOCKED
	return self_alt - top


# Topmost visible tile altitude at `cell`, scanned across every
# TileMapLayer the grid was built from. Returns NaN if no layer has a
# painted tile at this cell (caller treats that as "void"). Independent of
# the merge's tallest-walkable bias, so high-variant cubes, decorative
# overlays, etc. all participate. Public so the debug overlay can render
# the value the shadow cutoff actually compares against.
func highest_visible_top(cell: Vector2i) -> float:
	if _grid == null:
		return NAN
	var found := false
	var best: float = -INF
	for layer in _grid.layers_readonly():
		if layer == null:
			continue
		var data := _grid.inspect_tile_at(layer, cell)
		if data == null:
			continue
		var t: float = float(data.visual_top)
		if not found or t > best:
			best = t
			found = true
	return best if found else NAN


# Registers an additional enter-cost on a cell. Passing 0.0 clears the entry.
# Penalty is added to the base step cost every time a search considers moving
# INTO `cell`, so a large value (>1.0) forces detours, a small value nudges.
func set_cell_penalty(cell: Vector2i, penalty: float) -> void:
	_penalty_version += 1
	if penalty == 0.0:
		_cell_penalties.erase(cell)
		return
	_cell_penalties[cell] = penalty


func clear_cell_penalty(cell: Vector2i) -> void:
	_penalty_version += 1
	_cell_penalties.erase(cell)


func get_cell_penalty(cell: Vector2i) -> float:
	return _cell_penalties.get(cell, 0.0)


## Drop every registered cell penalty. Callers: scene teardown, world reload,
## or test setup. Not called by rebuild() — penalties track live world objects
## that outlive the grid, so rebuild intentionally preserves them.
func clear_all_cell_penalties() -> void:
	_penalty_version += 1
	_cell_penalties.clear()


## Drop every registered traversal edge (ladders). Same contract as
## clear_all_cell_penalties: world teardown only — rebuild() preserves and
## re-applies edges because their structures outlive the grid. The balance
## simulator calls this between runs on its reused Pathfinder.
func clear_all_traversal_edges() -> void:
	_traversal_edges.clear()
	if _grid != null and _grid.has_method(&"clear_traversal_edges"):
		_grid.clear_traversal_edges()
	graph_changed.emit()


# Register a bidirectional traversal edge between two 4-connected cells that
# bypasses shape-based altitude checks. Ladders use this to let the player
# step between a floor at altitude A and a floor at altitude A+2k on the
# adjacent cell. Survives Pathfinder.rebuild(). The edge is live on the
# current grid immediately — no manual rebuild needed.
func add_traversal_edge(a: Vector2i, b: Vector2i) -> void:
	var key := _traversal_key(a, b)
	if _traversal_edges.has(key):
		return
	_traversal_edges[key] = [a, b]
	if _grid != null:
		_grid.add_traversal_edge(a, b)
	graph_changed.emit()


## Announce that the graph changed WITHOUT rebuilding it.
##
## For a structure whose effect is entirely an occupant claim — a fence blocks
## its cell purely through blocks_movement(), painting no geometry — there is
## nothing to re-ingest, so rebuild() would be a full grid scan to reach the
## same state. But the emission itself still has to happen: graph_changed is
## what drops the cached reachability set (`_reach_anchor`) that the action menu
## and UXOverlay read, and without it a fenced cell stays reachable in the UI
## until something else forces a rebuild.
func notify_graph_changed() -> void:
	graph_changed.emit()


## True iff a bidirectional traversal edge exists between `a` and `b`. Used by
## movers (Player) to detect ladder steps and adjust per-step timing. Delegates
## to TileGrid when a grid is built (O(1) dict lookup); falls back to the
## Pathfinder registry between rebuilds.
func has_traversal_edge(a: Vector2i, b: Vector2i) -> bool:
	if _grid != null:
		return _grid.has_traversal_edge(a, b)
	return _traversal_edges.has(_traversal_key(a, b))


func remove_traversal_edge(a: Vector2i, b: Vector2i) -> void:
	var key := _traversal_key(a, b)
	if not _traversal_edges.has(key):
		return
	_traversal_edges.erase(key)
	if _grid != null:
		_grid.remove_traversal_edge(a, b)
	graph_changed.emit()


# Canonicalize a 2-cell pair to an order-independent StringName key so
# add/remove/has behave the same regardless of argument order.
static func _traversal_key(a: Vector2i, b: Vector2i) -> StringName:
	var lo: Vector2i = a
	var hi: Vector2i = b
	if b.y < a.y or (b.y == a.y and b.x < a.x):
		lo = b; hi = a
	return StringName("%d,%d|%d,%d" % [lo.x, lo.y, hi.x, hi.y])


func grid() -> TileGrid:
	return _grid


## A viewport position (InputEventMouse.position, Viewport.get_mouse_position) in
## world space, whatever the camera's zoom and offset. What resolve_click takes.
func screen_to_world(at: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * at


# Resolves a global-space click position to the walkable cell visible under
# that pixel. Altitude-aware: tile art at altitude A is drawn A*HALF_STEP_PX
# pixels above the grid plane. The visual lift may come from:
#   (a) the layer's position offset (handled by to_local automatically), or
#   (b) tile art shifts (texture_origin), which to_local does NOT handle.
# We compute a net shift = total altitude lift minus what the layer's position
# already accounts for. This works regardless of how the designer chose to
# visually elevate the layer.
#
# Iterates layer altitudes descending (highest first) so that a plateau
# visually covering a ground cell beneath it wins the click.
#
# Returns NO_CELL if no acceptable cell is under the cursor.
#
# accept: optional Callable(cell: Vector2i) -> bool deciding whether a candidate
# cell (the one under the cursor at the altitude being iterated) is a valid
# resolution target. Cells the predicate rejects are skipped, so iteration
# continues to lower altitudes — the topmost ACCEPTED cell wins. When omitted,
# the default is terrain-walkable: movement, traversal, and hover-move resolve
# the topmost walkable cell (a rock-occupied cell stays terrain-walkable, so it
# resolves and the remove-rock action can run; find_path rejects it for movement
# separately). The interaction layer passes a "walkable OR has an available
# action" predicate so non-walkable but actionable tiles (water) also resolve —
# no tile-type special-casing lives here.
func resolve_click(global_pos: Vector2, accept: Callable = Callable()) -> Vector2i:
	if _grid == null:
		return NO_CELL

	for alt in _grid.altitudes_desc():
		for i in range(tile_map_layers.size() - 1, -1, -1):
			var layer: TileMapLayer = tile_map_layers[i]
			if layer == null:
				continue
			if _grid.layer_altitude(layer) != alt:
				continue
			var local := layer.to_local(global_pos)
			# Each layer is expected to be visually lifted to match its altitude
			# via layer.position.y = -alt * HALF_STEP_PX. When that holds,
			# net_shift resolves to 0 and clicks land on the correct cell. If a
			# layer instead bakes altitude into tile texture_origin with
			# position.y = 0, net_shift = alt * HALF_STEP_PX still compensates.
			# Independent of any "reference" layer, so it works regardless of
			# which altitudes exist or what order layers are wired in.
			var net_shift := float(alt) * HALF_STEP_PX + layer.position.y
			var shifted := local + Vector2(0.0, net_shift) - VISUAL_SURFACE_OFFSET
			var cell := layer.local_to_map(shifted)
			# Cheap test first. Both gates are pure predicates and a cell must
			# pass BOTH, so the order can't change which cell resolves — but
			# `accept` is the expensive one. The interaction predicate
			# (walkable OR has_any_action) evaluates the whole action registry:
			# an ActionContext alloc + a cached BFS + is_offerable on every
			# action, each scanning a 3x3 block. Probing it for cells that don't
			# even belong to this layer ran that sweep up to once per altitude
			# tier, every frame, just to hover.
			if _grid.layer_of(cell) != layer:
				continue
			var ok: bool = accept.call(cell) if accept.is_valid() else _grid.is_terrain_walkable(cell)
			if not ok:
				continue
			return cell
	return NO_CELL


# Projects a global-space point onto the iso plane at altitude `alt` and
# returns the cell whose visual footprint contains that point on that plane.
# Walkability-agnostic. Returns NO_CELL if no layers are configured.
#
# Primitive used by the UX overlay to iterate altitudes when classifying which
# face (top / SW / SE) of a cube the cursor is over.
func project_to_altitude(global_pos: Vector2, alt: int) -> Vector2i:
	if tile_map_layers.is_empty():
		return NO_CELL
	var ref: TileMapLayer = null
	for L in tile_map_layers:
		if L != null:
			ref = L
			break
	if ref == null:
		return NO_CELL
	var local := ref.to_local(global_pos)
	var net_shift := float(alt) * HALF_STEP_PX + ref.position.y
	var shifted := local + Vector2(0.0, net_shift) - VISUAL_SURFACE_OFFSET
	return ref.local_to_map(shifted)


# World space (global) <-> cell conversion. Uses the first layer as the
# reference grid. Altitude is always applied separately by the caller — this
# function returns the altitude-0 world position of the cell origin, BEFORE
# VISUAL_SURFACE_OFFSET is added.
#
# The ref layer's own visual altitude lift (layer.position.y = -alt * HALF_STEP_PX)
# is stripped out so the result stays in the altitude-0 frame regardless of
# which layer happens to be the reference.
func cell_to_world(cell: Vector2i) -> Vector2:
	var ref := _reference_layer()
	if ref == null:
		return Vector2.ZERO
	var p := ref.to_global(ref.map_to_local(cell))
	p.y -= ref.position.y
	return p


func world_to_cell(global_pos: Vector2) -> Vector2i:
	var ref := _reference_layer()
	if ref == null:
		return NO_CELL
	# Inverse of cell_to_world: the input is in the altitude-0 frame, so add
	# back the ref layer's lift before converting to its local cell grid.
	var adjusted := Vector2(global_pos.x, global_pos.y + ref.position.y)
	return ref.local_to_map(ref.to_local(adjusted))


# ----------------------------------------------------------------------------
# Internal helpers
# ----------------------------------------------------------------------------

func _cell_enter_cost(cell: Vector2i) -> float:
	var elevation_cost: float = float(_grid.ramp_size(cell)) * _RAMP_PENALTY_PER_STEP
	var penalty: float = _cell_penalties.get(cell, 0.0)
	# Occupant-based penalty (frailejones, future signage). Migrated occupants
	# expose walk_penalty() instead of writing into _cell_penalties — keeps
	# placement and removal a single set_occupant/clear_occupant call without a
	# parallel penalty registration. _cell_penalties is preserved for any
	# callers that haven't migrated.
	var occ: Node2D = _grid.occupant_at(cell)
	if occ != null and occ.has_method(&"walk_penalty"):
		penalty += float(occ.call(&"walk_penalty"))
	return elevation_cost + penalty


static func _heuristic(a: Vector2i, b: Vector2i) -> float:
	return float(absi(a.x - b.x) + absi(a.y - b.y))


func _reconstruct_path(came_from: Dictionary, end_cell: Vector2i,
		start: Vector2i) -> Array[Vector2i]:
	# came_from[cell] = the cell it was reached from. Walk back from the goal;
	# the start has no entry and is appended at the end.
	var reversed: Array[Vector2i] = []
	var c: Vector2i = end_cell
	while came_from.has(c):
		reversed.append(c)
		c = came_from[c]
	reversed.append(start)
	reversed.reverse()
	return reversed


func _reference_layer() -> TileMapLayer:
	# First configured layer is the reference grid. With the new architecture
	# layers are paint slots with no logical altitude meaning, so any layer
	# would do — we pick the first for determinism.
	for layer in tile_map_layers:
		if layer != null:
			return layer
	return null
