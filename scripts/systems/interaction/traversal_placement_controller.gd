class_name TraversalPlacementController
extends Node

# ============================================================================
# TraversalPlacementController
# ============================================================================
#
# Second-click placement mode for traversal structures. Invoked by
# TileInteractionController once the player picks a traversal kind from the
# radial menu — wherever the player stands. Enters AWAITING_ENDPOINT; the next
# left-click resolves the far endpoint and validates it. If the player is not
# next to the origin, it enters APPROACHING and walks them there first; the
# traversal is re-validated, PAID FOR and built on arrival, so a walk that gets
# interrupted costs nothing. Right-click or Escape cancels in either mode; a
# left-click during the walk is refused (ClickToMoveController asks
# is_approaching()).
#
# What differs between a bridge, a ladder and a fence is in their
# TraversalBlueprints; nothing below branches on the kind.
#
# This node should sit BEFORE TileInteractionController in the scene tree so
# its `_unhandled_input` runs first while placement mode is active.
#
# ============================================================================


const GROUP_NAME: StringName = &"traversal_placement_controller"


## The second click opened: `kind` is awaiting its endpoint.
signal placement_began(kind: StringName)
## The second click closed. `built` separates a finished structure from an
## abandoned one, which nothing else can: `cancel()` is the single teardown for
## success, cancellation and rejection alike, so a listener watching it alone
## would see a completed ladder and a right-click escape as the same event.
signal placement_ended(kind: StringName, built: bool)


## APPROACHING: the endpoint is aimed and accepted, and the player is walking to
## a cell beside the origin. Nothing is charged or built until they arrive.
enum Mode { IDLE, AWAITING_ENDPOINT, APPROACHING }


@export var pathfinder: Pathfinder
@export var structure_layer_manager: StructureLayerManager
@export var world: Node2D
@export var ux_overlay: UXOverlay
## When true, prints a one-line diagnostic on every left-click during
## placement: the resolved cell, preview-valid state, and the blueprint's
## verdict on the click target. Cheap but spammy — leave off in normal play.
@export var debug_logging: bool = false


var _mode: Mode = Mode.IDLE
## The kind being placed and where from. Null while IDLE.
var _blueprint: TraversalBlueprint
var _site: PlacementSite
var _placer: StructurePlacer
var _preview_placer: StructurePlacer
var _preview_cells: Array[Dictionary] = []
var _preview_hover_cell: Vector2i = Pathfinder.NO_CELL
var _preview_valid: bool = false
## The end the ghost stops at, short of the hovered cell when the purse is.
var _preview_far: Vector2i = Pathfinder.NO_CELL
## Whether the open placement got as far as being charged for. Read by cancel()
## to tell a finished structure from an abandoned one.
var _paid_this_placement: bool = false
## The accepted endpoint, held across the APPROACHING walk.
var _far_cell: Vector2i = Pathfinder.NO_CELL
## Whether the last placement to close was paid for. Lets the arrival path tell
## a build from a rejection after cancel() has already reset the live flag.
var _last_ended_paid: bool = false
var _player: Player

var _blueprints: Array[TraversalBlueprint] = [
	BridgeBlueprint.new(), LadderBlueprint.new(), FenceBlueprint.new(),
]


func _enter_tree() -> void:
	add_to_group(GROUP_NAME)


func _ready() -> void:
	if pathfinder == null:
		pathfinder = get_tree().get_first_node_in_group(Pathfinder.GROUP_NAME) as Pathfinder
	if structure_layer_manager == null:
		structure_layer_manager = get_tree().get_first_node_in_group(
			StructureLayerManager.GROUP_NAME
		) as StructureLayerManager
	_placer = StructurePlacer.new(structure_layer_manager)
	_preview_placer = StructurePlacer.new(structure_layer_manager, true)
	_player = get_tree().get_first_node_in_group(&"player") as Player
	ResourceLedger.resource_changed.connect(_on_resource_changed)


# ----------------------------------------------------------------------------
# Public API
# ----------------------------------------------------------------------------

func begin(origin: Vector2i, kind: StringName) -> void:
	if pathfinder == null or structure_layer_manager == null:
		push_error("TraversalPlacementController.begin(): dependencies not wired.")
		return
	if _require_grid() == null:
		return
	var found := _blueprints.filter(
			func(b: TraversalBlueprint) -> bool: return b.kind == kind)
	if found.is_empty():
		push_error("TraversalPlacementController.begin(): unknown kind '%s'." % kind)
		return
	_blueprint = found[0]
	_site = PlacementSite.new(pathfinder, origin, _player)
	_mode = Mode.AWAITING_ENDPOINT
	_paid_this_placement = false
	_preview_hover_cell = Pathfinder.NO_CELL
	placement_began.emit(kind)
	if ux_overlay:
		ux_overlay.enter_placement_mode(origin, _blueprint.candidates(_site), _is_valid_endpoint)


# The overlay's hint, which ignores the balance; the ghost carries that.
func _is_valid_endpoint(cell: Vector2i) -> bool:
	return _site != null and _blueprint.verdict(_site, cell) == TraversalBlueprint.OK


# Returns the current Pathfinder grid, or null (with a warning) when it isn't
# built, so a late / failed rebuild doesn't crash the placement UI.
func _require_grid() -> TileGrid:
	if pathfinder == null:
		return null
	var g := pathfinder.grid()
	if g == null:
		push_warning("TraversalPlacementController: pathfinder grid is null — cannot proceed.")
	return g


func cancel() -> void:
	# cancel() is also the success teardown and is called defensively from paths
	# that were never placing, so the signal is raised only for a placement that
	# was actually open, and carries whether it got built.
	var was_mode: Mode = _mode
	var ended_kind: StringName = _blueprint.kind if _blueprint != null else &""
	_clear_preview()
	if structure_layer_manager != null:
		structure_layer_manager.reset_preview_tint()
	_mode = Mode.IDLE
	_blueprint = null
	_site = null
	_far_cell = Pathfinder.NO_CELL
	_preview_hover_cell = Pathfinder.NO_CELL
	_preview_valid = false
	_last_ended_paid = _paid_this_placement
	_paid_this_placement = false
	if ux_overlay:
		ux_overlay.exit_placement_mode()
		# The walk pin is ours only while approaching; otherwise it belongs to a
		# plain click-to-move and is left alone.
		if was_mode == Mode.APPROACHING:
			ux_overlay.release_destination()
	if was_mode != Mode.IDLE:
		placement_ended.emit(ended_kind, _last_ended_paid)


## True while aiming AND while walking to build: both keep the FTUE's second-click
## step up and keep TileInteractionController's right-click out of the way.
func is_placing() -> bool:
	return _mode != Mode.IDLE


## True while walking to build — a committed walk, which refuses left-click moves.
func is_approaching() -> bool:
	return _mode == Mode.APPROACHING


# ----------------------------------------------------------------------------
# Preview (ghost following the cursor between first and second click)
# ----------------------------------------------------------------------------

func _process(_delta: float) -> void:
	if _mode == Mode.APPROACHING:
		# is_moving() stays true between steps, so false means arrived or the path
		# aborted; _arrive tells the two apart by range.
		if _player == null or not _player.is_moving():
			_arrive()
		return
	if _mode != Mode.AWAITING_ENDPOINT or pathfinder == null:
		return
	var hover := _cell_aimed_at(get_viewport().get_mouse_position())
	if hover == _preview_hover_cell:
		return
	_preview_hover_cell = hover
	_refresh_preview(hover)


# Tokens can arrive under a still pointer, and the ghost's colour is their verdict.
func _on_resource_changed(id: StringName, _value: float, _delta: float) -> void:
	if id == ResourceLedger.TOKENS:
		_preview_hover_cell = Pathfinder.NO_CELL


# The cell a screen point aims at, for the hover and the click alike. A level
# structure is aimed on the origin's altitude plane whatever is there, so the ghost
# can turn red over water; the others take the tile under the point, since their far
# end is at another altitude.
func _cell_aimed_at(screen: Vector2) -> Vector2i:
	var at := pathfinder.screen_to_world(screen)
	if not _blueprint.is_level:
		return pathfinder.resolve_click(at)
	return pathfinder.world_to_cell(
			at + Vector2(0.0, _site.altitude_of(_site.origin) * Pathfinder.HALF_STEP_PX))


func _refresh_preview(hover: Vector2i) -> void:
	_clear_preview()
	_preview_valid = false
	_preview_far = Pathfinder.NO_CELL
	if hover == Pathfinder.NO_CELL or _require_grid() == null:
		return
	# The ghost on screen is what the click builds, so everything below judges the
	# end the money reaches, not the one hovered.
	var far := _affordable_end(hover)
	if far == Pathfinder.NO_CELL:
		return
	_preview_far = far
	var tiles := _blueprint.tiles(_site, far)
	if tiles.is_empty():
		return  # no such shape (a diagonal, say) — no ghost at all
	for tile in tiles:
		if _preview_placer.paint(tile["cell"], tile["kind"], tile["altitude"]):
			_preview_cells.append(tile)
	# Being too poor is part of "can this be built": a red ghost, not a click that
	# silently does nothing.
	_preview_valid = _blueprint.verdict(_site, far) == TraversalBlueprint.OK \
			and _can_afford(_blueprint.span(_site, far))
	if _preview_valid:
		structure_layer_manager.set_preview_valid()
	else:
		structure_layer_manager.set_preview_invalid()


func _clear_preview() -> void:
	for tile in _preview_cells:
		_preview_placer.erase(tile["cell"], tile["altitude"])
	_preview_cells.clear()


# Say no to an aim and stay in placement mode, so the player can re-aim.
func _refuse_aim() -> void:
	if not _preview_cells.is_empty():
		structure_layer_manager.flash_invalid()


# ----------------------------------------------------------------------------
# Input
# ----------------------------------------------------------------------------

# Esc in _input, as the journal does: PauseMenu is later in the tree and would take
# it in the unhandled pass, opening over a placement it left standing.
func _input(event: InputEvent) -> void:
	if _mode != Mode.IDLE and event.is_action_pressed(&"pause"):
		_abandon()


func _unhandled_input(event: InputEvent) -> void:
	if _mode == Mode.IDLE:
		return
	if _is_cancel(event):
		_abandon()
		return
	# While walking to build, only cancels are ours. A left-click is not consumed
	# here: ClickToMoveController refuses it itself (is_approaching).
	var mb := event as InputEventMouseButton
	if _mode == Mode.APPROACHING or mb == null \
			or not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return

	get_viewport().set_input_as_handled()
	# The other half of a double click on the wheel, which opened this placement: it
	# aims at nothing, and the fence it would buy is one the player never chose.
	if mb.double_click:
		return
	# Judged afresh: the pointer can have jumped here since the last frame's ghost.
	var aimed := _cell_aimed_at(mb.position)
	_site.refresh()
	_preview_hover_cell = aimed
	_refresh_preview(aimed)
	if debug_logging:
		_log_click_diagnostic(aimed)
	if not _preview_valid:
		_refuse_aim()
		return
	_approach_or_place(_preview_far)


func _abandon() -> void:
	if _mode == Mode.APPROACHING and _player != null:
		_player.stop()
	cancel()
	get_viewport().set_input_as_handled()


static func _is_cancel(event: InputEvent) -> bool:
	var click := event as InputEventMouseButton
	return click != null and click.pressed and click.button_index == MOUSE_BUTTON_RIGHT


# ----------------------------------------------------------------------------
# Approach (walk to the origin, then build)
# ----------------------------------------------------------------------------

# Build now if the player already stands beside the origin; otherwise walk them
# there and build on arrival.
func _approach_or_place(far_cell: Vector2i) -> void:
	var avoid := _standing_exclusions(far_cell)
	if _player == null or _in_build_range(_player.current_cell, avoid):
		_place(far_cell)
		return
	var path := _approach_path(avoid)
	if path.size() < 2:
		_refuse_aim()
		return
	path.remove_at(0)  # the player already stands on the start cell
	_far_cell = far_cell
	_mode = Mode.APPROACHING
	# The ghost stays painted as the promise of what gets built; the endpoint
	# hints go, and the committed pin marks where the player is heading.
	if ux_overlay:
		ux_overlay.exit_placement_mode()
		ux_overlay.pin_destination(_site.origin, true)
	_player.follow_path(path)


func _arrive() -> void:
	var origin := _site.origin
	# Out of range = the path aborted (the graph changed under the walk).
	if _player != null \
			and not _in_build_range(_player.current_cell, _standing_exclusions(_far_cell)):
		cancel()
		_flash_denied(origin)
		return
	_place(_far_cell)
	# _place always closes the placement. Unpaid = rejected on arrival (blocked
	# meanwhile, or the balance dropped): say so, since the player walked for it.
	if not _last_ended_paid:
		_flash_denied(origin)


# Cells the player must not build from, because the validator refuses a build
# with the player on them.
func _standing_exclusions(far_cell: Vector2i) -> Dictionary:
	var out: Dictionary = {}
	for c in _blueprint.keep_clear(_site, far_cell):
		out[c] = true
	return out


# Same range rule as the build actions' TileAction._range_ok: one of the 8 cells
# around the origin.
func _in_build_range(cell: Vector2i, avoid: Dictionary) -> bool:
	return cell != Pathfinder.NO_CELL and not avoid.has(cell) \
			and TileGrid.chebyshev(_site.origin, cell) == 1


# Shortest path (start included) to a walkable cell beside the origin that is not
# in `avoid`, or [] when none is reachable.
func _approach_path(avoid: Dictionary) -> Array[Vector2i]:
	return pathfinder.shortest_path_to_any(_player.current_cell,
			TileGrid.block_around(_site.origin).filter(_in_build_range.bind(avoid)))


# flash_denied renders only in the overlay's HOVER state, so call after cancel().
func _flash_denied(cell: Vector2i) -> void:
	if ux_overlay:
		ux_overlay.flash_denied(cell)


# ----------------------------------------------------------------------------
# Placement
# ----------------------------------------------------------------------------

func _place(far_cell: Vector2i) -> void:
	_try_place(far_cell)
	cancel()


func _try_place(far_cell: Vector2i) -> void:
	if _require_grid() == null:
		return
	# Things can have moved in since the preview was drawn.
	_site.refresh()
	var far := _affordable_end(far_cell)
	if far == Pathfinder.NO_CELL:
		return
	var verdict := _blueprint.verdict(_site, far)
	if verdict != TraversalBlueprint.OK:
		push_warning("%s placement rejected: %s (origin=%s, far=%s)."
				% [String(_blueprint.kind).capitalize(), verdict, _site.origin, far])
		return
	# Charged at commit, after the verdict, so a rejected aim costs nothing — and
	# all at once: paying per fence could run out midway and leave half a wall,
	# which the player did not ask for and cannot undo for free.
	var span: int = _blueprint.span(_site, far)
	if not _pay(span):
		return

	var planned := _blueprint.structures(_site, far, _placer)
	var standing: Array[Traversal] = []
	for structure in planned:
		world.add_child(structure)
		if structure.build():
			standing.append(structure)
		else:
			# build() rolls its own paint back; just drop the node.
			structure.queue_free()
	# One sweep from the first click outward, after everything is down: each fence
	# turns its neighbours' art, and the flash takes a cell's picture over for a
	# second (see SpawnFlash).
	SpawnFlash.flash_built(standing, _placer, _site.origin)
	# Refund only what failed. A partial run is still a fence the player owns.
	_refund(span * (planned.size() - standing.size()) / planned.size())


# ----------------------------------------------------------------------------
# Placement cost
# ----------------------------------------------------------------------------

# The scene's UnlockState. Null (bare test scenes, tools) means placement is
# free — the token economy only exists where the node does.
func _unlocks() -> UnlockState:
	return get_tree().get_first_node_in_group(UnlockState.GROUP) as UnlockState


## The end the player can pay for: `far` itself, one short of it for a kind that
## can be cut short, or NO_CELL when nothing is left of it.
func _affordable_end(far: Vector2i) -> Vector2i:
	var want: int = _blueprint.span(_site, far)
	var unlocks := _unlocks()
	return _blueprint.within_budget(_site, far, want if unlocks == null
			else unlocks.max_affordable_tiles(want))


## "Could this be paid for right now?" Never charges.
func _can_afford(tiles: int) -> bool:
	var unlocks := _unlocks()
	return unlocks == null \
			or unlocks.can_afford_placement(_blueprint.kind, tiles)


## Charge for `tiles` at once, all or nothing.
func _pay(tiles: int) -> bool:
	var unlocks := _unlocks()
	_paid_this_placement = unlocks == null \
			or unlocks.try_pay_placements(_blueprint.kind, tiles)
	return _paid_this_placement


## Undo of _pay for what failed to build.
func _refund(tiles: int) -> void:
	var unlocks := _unlocks()
	if tiles > 0 and unlocks != null:
		unlocks.refund_placements(_blueprint.kind, tiles)


# ----------------------------------------------------------------------------
# Removal
# ----------------------------------------------------------------------------

## Erase a traversal's tiles, free its node, and tell pathfinding.
## Traversal.despawn clears its own occupant claims before freeing.
##
## Only a traversal whose tiles are real TERRAIN needs the grid re-ingested (see
## Traversal.changes_terrain). A fence or a ladder paints into
## TileGrid._DECORATIVE and does its work through an occupant claim or a
## traversal edge, both already applied to the live grid — so removing one costs
## an announcement instead of an 18.7 ms rebuild.
func remove_traversal(t: Traversal) -> void:
	if t == null or not is_instance_valid(t):
		return
	var was_terrain: bool = t.changes_terrain()
	t.despawn(_placer)
	if pathfinder == null:
		return
	if was_terrain:
		pathfinder.rebuild()
	else:
		pathfinder.notify_graph_changed()


# ----------------------------------------------------------------------------
# Diagnostics
# ----------------------------------------------------------------------------

# Print why a second click would fail: a specific reason instead of a red flash.
func _log_click_diagnostic(far_cell: Vector2i) -> void:
	var reason := "NO_CELL (click off grid)"
	var far := Pathfinder.NO_CELL
	if far_cell != Pathfinder.NO_CELL:
		far = _affordable_end(far_cell)
		reason = "UNAFFORDABLE" if far == Pathfinder.NO_CELL else _blueprint.verdict(_site, far)
	print("[TPC] kind=%s origin=%s (alt %d) click=%s (alt %d) reaches=%s preview_valid=%s -> %s" % [
		_blueprint.kind, _site.origin, _site.altitude_of(_site.origin),
		far_cell, _site.altitude_of(far_cell), far, _preview_valid, reason,
	])
