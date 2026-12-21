class_name TileInteractionController
extends Node

## Handles right-click tile interactions via a radial icon menu driven by an
## ActionRegistry: every right-click builds an ActionContext, asks the
## registry which TileActions are available for that cell, groups them by
## `action.group` into submenus, and shows only the resulting entries.
## Empty availability -> no menu, UXOverlay flashes denied.

const GROUP_NAME: StringName = &"tile_interaction_controller"

# Prefix for submenu-group pseudo-ids. Keeps the group id namespace disjoint
# from TileAction.id so `_on_item_selected` can't mistake a stale submenu-
# parent click for a missing action (even if an action is ever registered
# with id == &"build").
const _GROUP_ID_PREFIX: String = "group:"

# Action scripts — preloaded so Godot's class_name global cache is populated
# before _ready(). Listing them explicitly here also makes the set of
# registered actions easy to audit in one place.
const _ACTION_INSPECT: GDScript = preload("res://scripts/systems/actions/action_inspect.gd")
const _ACTION_PLANT_SPECIES: GDScript = preload("res://scripts/systems/actions/action_plant_species.gd")
const _ACTION_REMOVE_FRAILEJON: GDScript = preload("res://scripts/systems/actions/action_remove_frailejon.gd")
const _ACTION_BUILD_BRIDGE: GDScript = preload("res://scripts/systems/actions/action_build_bridge.gd")
const _ACTION_REMOVE_BRIDGE: GDScript = preload("res://scripts/systems/actions/action_remove_bridge.gd")
const _ACTION_BUILD_LADDER: GDScript = preload("res://scripts/systems/actions/action_build_ladder.gd")
const _ACTION_REMOVE_LADDER: GDScript = preload("res://scripts/systems/actions/action_remove_ladder.gd")
const _ACTION_BUILD_FENCE: GDScript = preload("res://scripts/systems/actions/action_build_fence.gd")
const _ACTION_REMOVE_FENCE: GDScript = preload("res://scripts/systems/actions/action_remove_fence.gd")
const _ACTION_REMOVE_ROCK: GDScript = preload("res://scripts/systems/actions/action_remove_rock.gd")
const _ACTION_BUILD_CAMERA_TRAP: GDScript = preload("res://scripts/systems/actions/action_build_camera_trap.gd")
const _ACTION_VIEW_CAMERA_TRAP: GDScript = preload("res://scripts/systems/actions/action_view_camera_trap.gd")
const _ACTION_REMOVE_CAMERA_TRAP: GDScript = preload("res://scripts/systems/actions/action_remove_camera_trap.gd")

# The species the player can sow, with the glyph each shows in the radial and
# the hotbar. Ids match ObjectPainter's registry and UnlockState's prices;
# grasses are deliberately absent — they colonise, they are not sown.
const _PLANTABLE: Array[Dictionary] = [
	{"id": &"frailejon", "icon": preload("res://assets/sprites/UX/icons/frailejon.tres")},
	{"id": &"espeletia_barclayana", "icon": preload("res://assets/sprites/UX/icons/espeletia_barclayana.tres")},
	{"id": &"espeletia_hartwegiana", "icon": preload("res://assets/sprites/UX/icons/espeletia_hartwegiana.tres")},
	{"id": &"hypericum", "icon": preload("res://assets/sprites/UX/icons/hypericum.tres")},
	{"id": &"arcytophyllum", "icon": preload("res://assets/sprites/UX/icons/arcytophyllum.tres")},
]
const _ACTION_EXTINGUISH_FIRE: GDScript = preload("res://scripts/systems/actions/action_extinguish_fire.gd")
const _ACTION_IGNITE_FIRE: GDScript = preload("res://scripts/systems/actions/action_ignite_fire.gd")

# Visuals for submenu group nodes — rendered as parent items on the wheel
# whose submenu children are the individual TileActions in that group.
const _GROUP_ICONS: Dictionary = {
	&"plant": preload("res://assets/sprites/UX/icons/group_plant.tres"),
	&"build": preload("res://assets/sprites/UX/icons/group_build.tres"),
}

const _CENTER_ICON: Texture2D = preload("res://assets/sprites/UX/icons/center.tres")


@export var pathfinder: Pathfinder
@export var player: Player
@export var world: Node2D
@export var traversal_placement_controller: TraversalPlacementController

var _pending_cell: Vector2i

# Walk-then-act state. When an action is selected on a tile the player can't
# reach from where it stands, the player walks to a reachable neighbour and the
# action fires on arrival. `_pending_action` != null means a walk is in flight;
# `_process` watches player.is_moving() drop to false to detect arrival.
var _pending_action: TileAction
var _pending_target: Vector2i

var _menu: Control  # RadialMenu instance
var _menu_layer: CanvasLayer
var _radial_menu_script: GDScript
var _registry: ActionRegistry
var _interaction_accept: Callable

var _ux_overlay: Node2D  # UXOverlay
var _frailejon_scene: PackedScene
var _camera_trap_scene: PackedScene

# --- Toast (used by ActionInspect) ------------------------------------------
var _toast_layer: CanvasLayer
var _toast_label: Label
var _toast_tween: Tween


func _enter_tree() -> void:
	add_to_group(GROUP_NAME)


func _ready() -> void:
	if pathfinder == null:
		pathfinder = get_tree().get_first_node_in_group(Pathfinder.GROUP_NAME) as Pathfinder
	if player == null:
		player = get_tree().get_first_node_in_group(&"player") as Player

	_ux_overlay = get_tree().get_first_node_in_group(UXOverlay.GROUP_NAME)
	if traversal_placement_controller == null:
		traversal_placement_controller = get_tree().get_first_node_in_group(
			TraversalPlacementController.GROUP_NAME
		) as TraversalPlacementController
	_radial_menu_script = load("res://scripts/ui/radial_menu.gd")
	_frailejon_scene = load("res://scenes/tools/frailejon.tscn")
	_camera_trap_scene = load("res://scenes/objects/camera_trap.tscn")

	_menu_layer = CanvasLayer.new()
	_menu_layer.layer = UILayers.RADIAL_MENU
	add_child(_menu_layer)

	_registry = ActionRegistry.new()
	_registry.register(_ACTION_INSPECT.new())
	# One plant action per sellable species. Every one registers here; which
	# of them the radial actually shows is decided by the unlock (and the
	# unlock by the run's ecosystem — UnlockState.is_available), so an absent
	# species is simply never unlockable rather than special-cased here.
	for entry: Dictionary in _PLANTABLE:
		_registry.register(_ACTION_PLANT_SPECIES.new(entry["id"], entry["icon"]))
	_registry.register(_ACTION_REMOVE_FRAILEJON.new())
	_registry.register(_ACTION_BUILD_BRIDGE.new())
	_registry.register(_ACTION_BUILD_LADDER.new())
	_registry.register(_ACTION_BUILD_FENCE.new())
	_registry.register(_ACTION_BUILD_CAMERA_TRAP.new())
	_registry.register(_ACTION_VIEW_CAMERA_TRAP.new())
	_registry.register(_ACTION_REMOVE_BRIDGE.new())
	_registry.register(_ACTION_REMOVE_LADDER.new())
	_registry.register(_ACTION_REMOVE_FENCE.new())
	_registry.register(_ACTION_REMOVE_ROCK.new())
	_registry.register(_ACTION_REMOVE_CAMERA_TRAP.new())
	_registry.register(_ACTION_EXTINGUISH_FIRE.new())
	# Debug-only (self-gates on Debug.enabled); registered unconditionally so the
	# F3 toggle works live rather than being baked in at _ready.
	_registry.register(_ACTION_IGNITE_FIRE.new())

	# General interaction-target rule, shared by the right-click handler and
	# UXOverlay hover: resolve the topmost cell that is walkable OR has an
	# available action. No tile-type special-casing.
	_interaction_accept = func(c: Vector2i) -> bool:
		return pathfinder.is_terrain_walkable(c) or has_any_action(c)


func _unhandled_input(event: InputEvent) -> void:
	if pathfinder == null or player == null:
		return
	if traversal_placement_controller and traversal_placement_controller.is_placing():
		return
	if not (event is InputEventMouseButton):
		return

	var mb := event as InputEventMouseButton
	if mb.button_index != MOUSE_BUTTON_RIGHT or not mb.pressed:
		return

	# Right-click while the player is moving = brake: stop where it is and drop
	# any in-flight walk-then-act, WITHOUT opening a menu. During walk-then-act
	# this is the ONLY way out — ClickToMoveController refuses left-clicks. The pending action
	# must be cancelled before the movement ends so the arrival poll (_process)
	# doesn't fire it. A second right-click, now that the player is static,
	# brings up the action menu normally (handled below).
	if player.is_moving():
		player.stop()
		_cancel_pending()
		get_viewport().set_input_as_handled()
		return

	# The action menu is the door to every placement, so gating it here is the
	# whole of "no building before the FTUE's build step". Below the brake above
	# on purpose: stopping a walk is part of the movement the FTUE has already
	# taught by then. Not consumed, for the same reason as click-to-move.
	# INSPECT opens the same menu earlier with only the magnifier in it (below).
	var build_allowed := TutorialGate.allows(TutorialGate.Action.BUILD)
	if not build_allowed and not TutorialGate.allows(TutorialGate.Action.INSPECT):
		return

	var global_pos := _event_global_position(mb)
	# Resolve the cell under the cursor with the general interaction rule: the
	# topmost cell that is walkable OR has an available action — so water /
	# burning tiles resolve with no tile-type special-casing here.
	var cell := pathfinder.resolve_click(global_pos, _interaction_accept)
	if cell == Pathfinder.NO_CELL:
		return

	var ctx := _build_context(cell)
	var actions := _registry.available_for(ctx)
	if not build_allowed:
		var inspect_only: Array[TileAction] = []
		for a in actions:
			if a.id == &"inspect":
				inspect_only.append(a)
		actions = inspect_only
	if actions.is_empty():
		# Resolved a tile (e.g. one you can move to) but no action applies —
		# flash so the player knows the click registered.
		if _ux_overlay and _ux_overlay.has_method(&"flash_denied"):
			_ux_overlay.flash_denied(cell)
		get_viewport().set_input_as_handled()
		return

	var items := _assemble_menu_items(actions, ctx)

	_pending_cell = cell
	var world_pos := pathfinder.cell_to_world(cell)
	var alt := pathfinder.altitude_center(cell)
	var tile_world := world_pos + Vector2(0.0, -alt * Pathfinder.HALF_STEP_PX)
	var tile_screen := get_viewport().get_canvas_transform() * tile_world
	_show_action_menu(tile_screen, items)
	get_viewport().set_input_as_handled()


## Read-only view of the cells currently occupied by planted frailejones,
## keyed by cell (values are the Node2D instances). Backed by the unified
## occupant registry on TileGrid — frailejones self-register in _ready and
## clear in _exit_tree, so this method is a thin facade kept for backwards
## compatibility with callers that ask "what cells have plants?".
func planted_cells() -> Dictionary:
	if pathfinder == null:
		return {}
	var grid := pathfinder.grid()
	if grid == null:
		return {}
	return grid.occupants_of_kind(&"frailejon")


## Callable(cell) -> bool used to resolve right-click / hover targets. A cell is
## a valid interaction target if it's walkable terrain (movable, plantable, …)
## OR at least one action is available on it (water to fill, fire to put out, …).
## The single general rule — no tile-type branches. Exposed so UXOverlay resolves
## hover cells by the exact same rule the right-click handler uses.
func interaction_accept() -> Callable:
	return _interaction_accept


## True iff at least one registered action is available on `cell`. This is the
## gate: any available action makes the tile interactable (opens the menu / shows
## a reticle). Availability is each action's own call over the four inputs
## (proximity, occupants, tile type, inventory).
## True while the player walks to perform an action picked from the menu.
func is_walk_committed() -> bool:
	return _pending_action != null


func has_any_action(cell: Vector2i) -> bool:
	if _registry == null:
		return false
	return not _registry.available_for(_build_context(cell)).is_empty()


## True iff right-clicking `cell` would offer at least one non-debug action
## (plant, build, remove, identify, extinguish, …). Used by UXOverlay to choose
## between the solid and dim circle rows. Proximity is enforced by each action,
## so far cells return false naturally.
##
## Inspect used to be excluded here as a dev-only readout. It identifies a plant
## into the journal now, which is as real a verb as planting one — and the cells
## it applies to already carried the trowel, so the reticle does not change.
func has_meaningful_action(cell: Vector2i) -> bool:
	if _registry == null:
		return false
	for action in _registry.available_for(_build_context(cell)):
		if not action.debug_only:
			return true
	return false


# ---------------------------------------------------------------------------
# Registry-driven menu assembly
# ---------------------------------------------------------------------------

func _build_context(cell: Vector2i) -> ActionContext:
	var ctx := ActionContext.new()
	ctx.cell = cell
	ctx.tile = pathfinder.get_tile(cell)
	ctx.player_cell = player.current_cell
	ctx.player = player
	ctx.tile_interaction = self
	ctx.traversal = traversal_placement_controller
	ctx.pathfinder = pathfinder
	ctx.unlocks = _unlocks_node()
	ctx.flora_codex = _flora_codex_node()
	# Cached BFS from the player's cell — lets is_offerable answer "can the player
	# reach a cell to act from?" without a per-action flood fill.
	ctx.reachable = pathfinder.reachable_from(player.current_cell)
	return ctx


# The scene's UnlockState, resolved lazily by group (it sits beside this
# controller in gameplay_base but _ready order is not guaranteed). Null in
# scenes without the token economy — actions treat that as all-unlocked.
var _unlocks: Node = null

func _unlocks_node() -> Node:
	if _unlocks == null or not is_instance_valid(_unlocks):
		_unlocks = get_tree().get_first_node_in_group(&"unlocks")
	return _unlocks


# The scene's FloraCodex, on the same lazy group lookup and the same null rule:
# a scene without one has no discovery system, and ActionInspect treats every
# species as already known there.
var _codex: Node = null

func _flora_codex_node() -> Node:
	if _codex == null or not is_instance_valid(_codex):
		_codex = get_tree().get_first_node_in_group(FloraCodex.GROUP)
	return _codex


# Partitions actions into top-level entries (group == &"") and submenu-wrapped
# groups (group != &""). Group order follows registration order; within a
# group, actions also keep registration order.
#
# Each entry carries "enabled" (from TileAction.is_enabled) so the wheel can dim
# an action the player can't currently pay for rather than hiding it. A group
# wrapper is enabled if ANY child is — dimming a submenu whose contents are
# usable would hide working actions behind a dead-looking icon.
func _assemble_menu_items(actions: Array[TileAction], ctx: ActionContext) -> Array[Dictionary]:
	var top: Array[Dictionary] = []
	var groups: Dictionary = {}            # StringName -> Array[Dictionary]
	var group_order: Array[StringName] = []
	for a in actions:
		var entry := {
			"id": String(a.id),
			# icon_for, not icon: inspect answers with a different glyph over a
			# plant the journal has not recorded yet.
			"icon": a.icon_for(ctx),
			"enabled": a.is_enabled(ctx),
		}
		if a.group == &"":
			top.append(entry)
		else:
			if not groups.has(a.group):
				groups[a.group] = []
				group_order.append(a.group)
			groups[a.group].append(entry)

	for group_id in group_order:
		var submenu: Array = groups[group_id]
		var any_enabled: bool = false
		for entry: Dictionary in submenu:
			if entry.get("enabled", true):
				any_enabled = true
				break
		top.append({
			"id": _GROUP_ID_PREFIX + String(group_id),
			"icon": _GROUP_ICONS.get(group_id),
			"enabled": any_enabled,
			"submenu": submenu,
		})
	return top


func _show_action_menu(screen_pos: Vector2, items: Array[Dictionary]) -> void:
	_close_menu()

	_menu = _radial_menu_script.new()
	_menu.center_icon_texture = _CENTER_ICON
	_menu_layer.add_child(_menu)
	_menu.item_selected.connect(_on_item_selected)
	_menu.closed.connect(_on_menu_closed)
	_menu.open(screen_pos, items)
	if _ux_overlay:
		_ux_overlay.lock_at(_pending_cell)


func _close_menu() -> void:
	if _menu and is_instance_valid(_menu):
		_menu.item_selected.disconnect(_on_item_selected)
		_menu.closed.disconnect(_on_menu_closed)
		_menu.queue_free()
		_menu = null
		# A walk-then-act has already swapped the lock for its committed pin.
		if _ux_overlay and _pending_action == null:
			_ux_overlay.unlock()


func _on_item_selected(id: String) -> void:
	# Submenu-parent pseudo-ids should never reach here (RadialMenu only emits
	# item_selected for leaves), but guard in case the contract changes.
	if id.begins_with(_GROUP_ID_PREFIX):
		return
	var action := _registry.find(StringName(id))
	if action == null:
		return
	var ctx := _build_context(_pending_cell)
	# State may have shifted between menu open and item click (player moved,
	# a structure got removed externally, etc.). Re-check reachability-aware
	# offerability against fresh context before doing anything.
	if not action.is_offerable(ctx):
		_deny(_pending_cell)
		return
	# Affordability is re-checked separately: the wheel dims an unaffordable
	# action, but that snapshot is taken when the menu opens, and the balance can
	# move before the click lands.
	if not action.is_enabled(ctx):
		_deny(_pending_cell)
		return
	# Already standing next to the target -> act immediately (unchanged UX). A
	# traversal build acts immediately from anywhere: it opens the second click
	# now, and TraversalPlacementController walks the player over once it is aimed.
	if action.is_available(ctx) or action.executes_from_afar:
		action.execute(ctx)
		if _ux_overlay:
			_ux_overlay.unlock()
		return
	# Otherwise walk to the nearest reachable standing cell and act on arrival.
	var approach := _best_approach_path(action, ctx)
	if approach.size() < 2:
		_deny(_pending_cell)
		return
	approach.remove_at(0)  # drop the start cell; player already stands there
	_pending_action = action
	_pending_target = _pending_cell
	player.follow_path(approach)
	# The menu's lock becomes the committed pin: the live circle on the target
	# for the whole walk. The menu's `closed` signal can't tear it down
	# (unlock is a no-op outside LOCKED).
	if _ux_overlay:
		_ux_overlay.unlock()
		_ux_overlay.pin_destination(_pending_target, true)


func _on_menu_closed() -> void:
	_menu = null
	if _ux_overlay and _pending_action == null:
		_ux_overlay.unlock()


# ---------------------------------------------------------------------------
# Walk-then-act
# ---------------------------------------------------------------------------

# Watch for the pending walk to end. is_moving() stays true between steps and
# while a path is queued, so a single true->false transition means the player
# either arrived or the path aborted — either way, re-check and act (or deny).
func _process(delta: float) -> void:
	_update_toast_position(delta, false)
	if _pending_action == null:
		return
	if player == null or player.is_moving():
		return
	var action := _pending_action
	var target := _pending_target
	_pending_action = null  # clear first so unlock/close guards see no pending
	var ctx := _build_context(target)
	# is_enabled as well as is_available: the walk takes real time, and a costed
	# action the player could afford when they clicked may be unaffordable by the
	# time they arrive.
	if action.is_available(ctx) and action.is_enabled(ctx):
		action.execute(ctx)
		# Player.arrived releases the pin too, but its frame order against this
		# _process is not fixed; release_destination is idempotent.
		if _ux_overlay:
			_ux_overlay.release_destination()
	else:
		_deny(target)


# Shortest reachable approach path to a cell this action can be performed from.
# Returns the full path (start included) or [] when no standing cell is reachable.
func _best_approach_path(action: TileAction, ctx: ActionContext) -> Array[Vector2i]:
	var best: Array[Vector2i] = []
	for s in action.standing_cells(ctx):
		if not ctx.reachable.has(s):
			continue
		var p := pathfinder.find_path(player.current_cell, s)
		if p.size() >= 2 and (best.is_empty() or p.size() < best.size()):
			best = p
	return best


func _cancel_pending() -> void:
	if _pending_action == null:
		return
	_pending_action = null
	if _ux_overlay:
		_ux_overlay.release_destination()


# Clear any lock or walk pin and flash a denied reticle on `cell`. flash_denied
# only renders in HOVER state, so both must be dropped first.
func _deny(cell: Vector2i) -> void:
	if _ux_overlay == null:
		return
	_ux_overlay.unlock()
	_ux_overlay.release_destination()
	if _ux_overlay.has_method(&"flash_denied"):
		_ux_overlay.flash_denied(cell)


# ---------------------------------------------------------------------------
# Actions called via ActionContext (previously private)
# ---------------------------------------------------------------------------

## The historical entry point — the FTUE and the sim bot plant the frailejón
## by name. Same path as every other species.
func plant_frailejon(cell: Vector2i) -> void:
	plant_species(cell, &"frailejon")


func plant_species(cell: Vector2i, kind: StringName) -> void:
	var data: WorldObjectData = ObjectPainter.data_for(kind)
	if not (data is PlantObjectData):
		push_warning("TileInteractionController.plant_species: '%s' is not a plant kind." % kind)
		return
	# Charge at commit — 1 token AND 1 water, one cell (see UnlockState:
	# planting is the only placement that spends the reserve). Instancing never
	# fails after this point (no validate step — _applies already vetted the
	# cell), so no refund path is needed.
	var unlocks := _unlocks_node()
	if unlocks != null and unlocks.has_method(&"try_pay_placement"):
		if not bool(unlocks.call(&"try_pay_placement", kind)):
			return

	# Natural ground cover on the cell (the action accepted it via
	# is_displaceable) is evicted by TileGrid.set_occupant when the new plant
	# claims the cell in its _ready — nothing to do here.
	var plant: Frailejon = _frailejon_scene.instantiate()
	plant.cell = cell
	# The scene's authored `data` is the frailejón; every other species is the
	# same scene with its own .tres swapped in before _ready (the rock pattern).
	plant.data = data

	# Place the Node2D at the altitude-0 world point for the cell. The plant
	# itself lifts its sprite visually in _ready() so the sort key stays
	# altitude-independent (same pattern as Player). It registers itself as
	# TileGrid occupant in _ready — Pathfinder reads its walk_penalty() during
	# step-cost calc, so no explicit set_cell_penalty call is needed here.
	world.add_child(plant)
	plant.global_position = pathfinder.cell_to_world(cell)
	# The player did this, so it gets the flash; the scatter at load does not.
	# It grows away from where they stand.
	plant.play_placed_flash(
		player.global_position if player != null else plant.global_position)


func remove_frailejon(cell: Vector2i) -> void:
	if pathfinder == null:
		return
	var grid := pathfinder.grid()
	if grid == null:
		return
	var node := grid.occupant_at(cell) as Frailejon
	if node == null:
		return
	# Frailejone clears its occupant claim in _exit_tree.
	node.queue_free()


## Free the rock at `cell` and rebuild pathfinding. Walkability flips back
## (rock.blocks_movement = true → cell was unwalkable; clearing the occupant
## reveals the underlying walkable tile), so reachability caches must be
## refreshed — same pattern as TraversalPlacementController.remove_traversal.
func remove_rock(cell: Vector2i) -> void:
	if pathfinder == null:
		return
	var grid := pathfinder.grid()
	if grid == null:
		return
	var node := grid.occupant_at(cell) as Rock
	if node == null:
		return
	# Rock clears its occupant claim in _exit_tree, and queue_free defers that to
	# the end of the frame — so clear it eagerly, or every query until then still
	# sees the rock.
	grid.clear_occupant(cell, node)
	node.queue_free()
	# ANNOUNCE, don't rebuild. A rock blocks purely through blocks_movement() on
	# its occupant claim; it paints no terrain, so there is nothing for a rebuild
	# to re-ingest and it would spend 18.7 ms reconstructing an identical grid.
	# clear_occupant already bumped TileGrid.structure_version, so the
	# pathfinder's resolved-edge cache drops itself; the emit is what refreshes
	# the reachability the action menu and UXOverlay read.
	pathfinder.notify_graph_changed()


## Stand a camera trap on `cell`, its lens pointing away from the player. Same
## shape as plant_species: pay at commit, and nothing after that can fail.
func place_camera_trap(cell: Vector2i) -> void:
	var unlocks := _unlocks_node()
	if unlocks != null and unlocks.has_method(&"try_pay_placement"):
		if not bool(unlocks.call(&"try_pay_placement", CameraTrap.KIND)):
			return
	var at: Vector2 = pathfinder.cell_to_world(cell)
	var from: Vector2 = player.global_position if player != null else at
	var trap: CameraTrap = _camera_trap_scene.instantiate()
	trap.cell = cell
	trap.faces_right = at.x >= from.x
	world.add_child(trap)
	trap.global_position = at
	trap.play_placed_flash(from)


func view_camera_trap(cell: Vector2i) -> void:
	var trap := _camera_trap_at(cell)
	if trap != null:
		get_tree().call_group(CameraTrapViewer.GROUP, &"open", trap)


func remove_camera_trap(cell: Vector2i) -> void:
	var trap := _camera_trap_at(cell)
	if trap == null:
		return
	# Now, not at the end of the frame when the node leaves the tree, so the
	# cell reads as free straight away. It never blocked, so no graph changed.
	pathfinder.grid().clear_occupant(cell, trap)
	trap.queue_free()


func _camera_trap_at(cell: Vector2i) -> CameraTrap:
	if pathfinder == null or pathfinder.grid() == null:
		return null
	return pathfinder.grid().occupant_at(cell) as CameraTrap


func begin_traversal(origin: Vector2i, kind: StringName) -> void:
	if traversal_placement_controller == null:
		push_warning("TileInteractionController: no TraversalPlacementController wired.")
		return
	traversal_placement_controller.begin(origin, kind)


## Remove whatever Traversal (bridge, ladder, future kinds) covers `cell`.
## Refuses to remove while the player stands on the traversal — matches the
## ActionRemove* is_available() guards but also protects scripted callers.
func remove_traversal_at(cell: Vector2i) -> void:
	if traversal_placement_controller == null:
		return
	var t: Traversal = traversal_placement_controller.find_traversal_at(cell)
	if t == null:
		return
	if is_player_on_traversal(t):
		push_warning(
			"TileInteractionController: refusing to remove traversal at %s — player stands on it."
			% cell
		)
		return
	traversal_placement_controller.remove_traversal(t)


func is_player_on_traversal(t: Traversal) -> bool:
	if player == null or t == null:
		return false
	return t.occupies_cell(player.current_cell)


# ---------------------------------------------------------------------------
# Toast (used by ActionInspect)
# ---------------------------------------------------------------------------

## Names something at the bottom of the screen for `duration` seconds, then
## fades. `key` is a TRANSLATION KEY, and it is assigned to the Label as-is: a
## Control re-translates whatever sits in `text` on
## NOTIFICATION_TRANSLATION_CHANGED, so the toast follows a locale change for
## free, where `tr(key)` would freeze it in the language it was raised in.
## Print one already-translated line at the bottom of the screen for `duration`
## seconds, then fade it.
##
## Takes TEXT, not a translation key, because its one caller composes a sentence
## from two keys (a phrasing template and a species name) and there is no key
## that names the result. The cost is the usual one: a Label holding a finished
## string does not re-translate itself on a locale change. That is accepted here
## and nowhere else — the line is on screen for 2.5s and the locale is chosen at
## the title screen, so the window in which it could go stale does not occur in
## play. Anything longer-lived must store the KEY and let Control translate it.
func show_message(text: String, duration: float) -> void:
	_ensure_toast()
	_toast_label.text = text
	_toast_label.modulate.a = 1.0
	var was_visible: bool = _toast_label.visible
	_toast_label.visible = true
	# A fresh caption appears where it belongs; one already up slides there.
	_update_toast_position(0.0, not was_visible)
	if _toast_tween and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(duration)
	_toast_tween.tween_property(_toast_label, "modulate:a", 0.0, 0.35)
	_toast_tween.tween_callback(func() -> void: _toast_label.visible = false)


## The toast's resting gap to the bottom of the screen, and its box height.
const _TOAST_BOTTOM_PX: float = 8.0
const _TOAST_HEIGHT_PX: float = 20.0
## How fast a caption rides up over (or back down from) the FTUE strip.
const _TOAST_LIFT_SPEED: float = 8.0
var _toast_lift: float = _TOAST_BOTTOM_PX


## While the FTUE strip is up the caption sits ABOVE it (the strip is at the
## bottom of the screen, exactly where the caption goes), and slides back down
## when the strip leaves. Pulled from the tutorial's `caption_floor` rather
## than pushed, so nothing here exists when there is no tutorial.
func _update_toast_position(delta: float, snap: bool) -> void:
	if _toast_label == null or not is_instance_valid(_toast_label) or not _toast_label.visible:
		return
	var target: float = _TOAST_BOTTOM_PX
	var tut := get_tree().get_first_node_in_group(TutorialController.GROUP)
	if tut != null and tut.has_method(&"caption_floor"):
		target = maxf(target, float(tut.call(&"caption_floor")))
	if snap:
		_toast_lift = target
	else:
		_toast_lift = lerpf(_toast_lift, target, 1.0 - exp(-_TOAST_LIFT_SPEED * delta))
	# Whole pixels: the label's text is a pixel font.
	var bottom: float = -roundf(_toast_lift)
	_toast_label.offset_bottom = bottom
	_toast_label.offset_top = bottom - _TOAST_HEIGHT_PX


func _ensure_toast() -> void:
	if _toast_layer != null and is_instance_valid(_toast_layer):
		return
	_toast_layer = CanvasLayer.new()
	_toast_layer.layer = UILayers.TOAST
	add_child(_toast_layer)
	_toast_label = Label.new()
	_toast_label.add_theme_color_override(&"font_color", Palette.TEXT)
	_toast_label.add_theme_color_override(&"font_shadow_color", Palette.with_alpha(Palette.SHADOW, 0.85))
	_toast_label.add_theme_constant_override(&"shadow_offset_x", 1)
	_toast_label.add_theme_constant_override(&"shadow_offset_y", 1)
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_toast_label.offset_top = -28.0
	_toast_label.offset_bottom = -8.0
	_toast_label.visible = false
	_toast_layer.add_child(_toast_label)


func _event_global_position(mb: InputEventMouseButton) -> Vector2:
	var viewport := get_viewport()
	var canvas_xform := viewport.get_canvas_transform()
	return canvas_xform.affine_inverse() * mb.position
