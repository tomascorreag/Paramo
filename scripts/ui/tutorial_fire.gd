class_name TutorialFire
extends RefCounted

## The one fire the FTUE lights itself: off the edge of the screen, inside the
## screen-edge aura's reach, and the shortest walk from the player that is. This
## picks the cell and lights it; what the strip says about it is
## TutorialController's. See dev-notes/ftue.md.

## Fuel the scripted fire is given, against FireDynamics' default of 1.0 (~10 s
## of burn). The player has to notice the glow, read the line, cross most of a
## screen and right-click — 10 s is not that, and a fire that burns out on the
## way teaches nothing. 30 is ~4 minutes at full intensity: not a timer the
## player can feel, which is the point.
const FUEL: float = 30.0

## Where the fire may be lit, as a signed distance BEYOND the edge of the screen
## in screen-heights (the same metric FireAuraOverlay shapes its glow with, so
## these are directly comparable to its EDGE_HOLD/REACH). _MIN is the floor for
## "genuinely off screen"; _MAX keeps it inside the aura (REACH 0.9, past which a
## fire contributes nothing and the player has no indicator to follow). Inside
## the band the pick is by WALK, not by screen distance: see rank().
const MIN_OFFSCREEN: float = 0.10
const MAX_OFFSCREEN: float = 0.60

## The longest walk the fire may be, in path cost (1 per flat step). The search
## never expands past it, so nothing across the map is even considered.
const MAX_WALK: float = 30.0
## A candidate's walk may be at most this many times its straight-line
## (Chebyshev) distance. This is the river rule: a cell ten steps away across
## water, reachable only by a bridge thirty steps upstream, is off screen and
## reachable and still the wrong fire — it is a detour, not a walk.
const MAX_DETOUR: float = 2.0

## However the camera is framed, never light a fire within this many cells of
## the player. The screen metric above is the real test; this is the guard
## against a camera state that makes a neighbouring cell read as off-screen.
const MIN_CELLS: int = 4

## How far INSIDE the frame the fire has to come before the follow step counts
## as done. Not zero: a fire whose flame is half off the edge has been found in
## the sense that matters, and holding the line until it is dead centre asks the
## player to keep walking past the thing they were sent to.
const ONSCREEN_INSET: float = 0.12

## Where it was lit, or NO_CELL for "there isn't one": before light(), after a
## search that found nowhere, and once the controller gives the fire up.
var cell: Vector2i = Pathfinder.NO_CELL

var _pathfinder: Pathfinder
var _player: Player


func is_lit() -> bool:
	return cell != Pathfinder.NO_CELL


## Start the fire, or leave `cell` at NO_CELL and let both fire steps skip
## themselves. Contained (it never spreads) and over-fuelled (it outlasts the
## walk): see FireManager.ignite for why those two concessions exist and why
## nothing else can reach them.
func light(pathfinder: Pathfinder, player: Player) -> void:
	_pathfinder = pathfinder
	_player = player
	cell = _pick()
	# can_ignite passed during the search and the ignition can still not take (no
	# grass source on the tileset, a null CellData). Treat it as no fire.
	if is_lit() and not FireManager.ignite(cell, true, FUEL):
		cell = Pathfinder.NO_CELL


## Where to light it: a cell that will BURN, off the edge of the screen but
## inside the aura's reach, and the SHORTEST WALK from the player that is — the
## lesson is "look at the glow, go there", not a trek.
##
## Walk costs come from Pathfinder.walk_costs_from, bounded at MAX_WALK,
## so nothing past that walk is a candidate at all; burnability from
## FireManager.can_ignite, so never water, rock or dirt. Ranking and the detour
## rule are in rank(), which is pure so it can be tested without a viewport.
func _pick() -> Vector2i:
	if _pathfinder == null or not is_instance_valid(_pathfinder) \
			or _player == null or not is_instance_valid(_player):
		return Pathfinder.NO_CELL
	var anchor: Vector2i = _player.current_cell
	var costs: Dictionary = _pathfinder.walk_costs_from(anchor, MAX_WALK)
	var candidates: Array[Dictionary] = []
	for c: Vector2i in costs:
		var cheb: int = TileGrid.chebyshev(c, anchor)
		if cheb < MIN_CELLS or not FireManager.can_ignite(c):
			continue
		candidates.append({
			"cell": c, "cost": float(costs[c]), "cheb": cheb,
			"sd": _offscreen_distance(c),
		})
	return rank(candidates)


## The pick, over candidates `{cell, cost, cheb, sd}` (walk cost, Chebyshev
## distance, off-screen distance). Detours (`cost > MAX_DETOUR * cheb`)
## are dropped first. Then the cheapest walk inside the off-screen band wins,
## ties to the cell nearer the edge.
##
## If the band is empty (a wide window, a player boxed in by water) the cheapest
## non-detour walk at all is taken, on screen or not — a fire the player can see
## a few steps away still teaches the douse; one across the map, which is what
## the old farthest-cell fallback lit, teaches a hike. No candidates at all
## returns NO_CELL and the arc is skipped whole.
static func rank(candidates: Array[Dictionary]) -> Vector2i:
	var best: Vector2i = Pathfinder.NO_CELL
	var best_key := Vector2(INF, INF)
	var fallback: Vector2i = Pathfinder.NO_CELL
	var fallback_cost: float = INF
	for c: Dictionary in candidates:
		var cost: float = c["cost"]
		if cost > MAX_DETOUR * float(c["cheb"]):
			continue
		if cost < fallback_cost:
			fallback_cost = cost
			fallback = c["cell"]
		var sd: float = c["sd"]
		if sd < MIN_OFFSCREEN or sd > MAX_OFFSCREEN:
			continue
		var key := Vector2(cost, sd)
		if key < best_key:
			best_key = key
			best = c["cell"]
	return best if best != Pathfinder.NO_CELL else fallback


## Is the fire far enough inside the frame to count as found?
func is_on_screen() -> bool:
	if not is_lit():
		return false
	var uv: Vector2 = _screen_uv(cell)
	return uv.x > ONSCREEN_INSET and uv.x < 1.0 - ONSCREEN_INSET \
			and uv.y > ONSCREEN_INSET and uv.y < 1.0 - ONSCREEN_INSET


## How far `at` sits BEYOND the edge of the screen, in screen-heights:
## positive outside (euclidean, so corners are handled), negative inside
## (distance to the nearest edge). The same signed distance FireAuraOverlay
## shapes its glow with, computed the same way, so a cell scored here at 0.35
## is a cell the aura will light at 0.35 of its falloff.
func _offscreen_distance(at: Vector2i) -> float:
	var uv: Vector2 = _screen_uv(at)
	var dx: float = maxf(maxf(-uv.x, uv.x - 1.0), 0.0)
	var dy: float = maxf(maxf(-uv.y, uv.y - 1.0), 0.0)
	var outside: float = sqrt(dx * dx + dy * dy)
	if outside > 0.0:
		return outside
	return -minf(minf(uv.x, 1.0 - uv.x), minf(uv.y, 1.0 - uv.y))


## A cell's position in normalized screen space: 0..1 on screen, outside it off.
## Built from the viewport's canvas transform rather than from a camera node, so
## it is correct whichever camera is current (the free-camera debug mode swaps
## it).
func _screen_uv(at: Vector2i) -> Vector2:
	var world: Vector2 = _pathfinder.cell_visual_center(at)
	var vp := _player.get_viewport()
	var size: Vector2 = vp.get_visible_rect().size
	if size.x <= 0.0 or size.y <= 0.0:
		return Vector2(0.5, 0.5)
	return (vp.get_canvas_transform() * world) / size
