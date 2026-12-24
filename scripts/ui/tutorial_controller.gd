class_name TutorialController
extends CanvasLayer

## The first-time-user experience: a hint strip that opens the run in the
## park's voice (two narrative lines), teaches the verbs of the game in the
## order the player needs them — walk, identify a frailejón, read it in the
## bitácora, buy it, plant it, identify a second species, buy and build a
## ladder — then gets out of the way, lets a fire start where the player can't
## see it, and teaches the last verb by making them go and put it out. A third
## narrative line signs off.
##
## The plant comes before the ladder because discovery gates the shop: a species
## is only for sale once it has been identified, so the one loop worth teaching
## first is find → read → buy → sow. ProceduralWorld guarantees a frailejón a
## few cells from the spawn (ObjectPainter.ensure_flagship_near), so the first
## step always has something on screen to point at.
##
## The fire arc is the one part of this that acts on the world rather than
## describing it. It is three steps: a QUIET one with no copy at all (the strip
## is gone and the player has the mountain), then a fire lit off-screen that the
## player follows the screen-edge aura to, then the douse. See the "the fire
## arc" constant block, and dev-notes/ftue.md.
##
## This is the script: the steps, what completes each, and what each allows. The
## panel is TutorialStrip and the fire is TutorialFire. Never pauses the game — the world
## keeps running underneath, which is the whole point of an FTUE that is supposed
## to feel smooth. It does gate the game's verbs (see TutorialGate): a verb the
## strip has not introduced yet does nothing, so the player cannot get ahead of
## the lesson or complete a step before being asked for it.
##
## The copy is the whole instruction, plus one glyph. An earlier version also drew
## a pulsing outline around the thing to click (the journal button, a target
## cell); it was removed as noise — the lines are short enough to be unambiguous,
## and a rectangle chasing the cursor competes with the world it is pointing into.
## What stayed is a MOUSE glyph leading the two steps that ask for a click, left
## or right button cut out of it (TutorialStrip): left/right is the one thing in
## this FTUE that a player can get wrong while having read the line correctly,
## and it is the part a glyph carries better than a word in a second language.
##
## Advancing is signal-driven, never polled: each instruction step names the
## signal that proves the player did the thing. There is no "close enough"
## heuristic and no timer — a step ends when the game itself reports the action.
## The narrative steps are the one exception, because there is no action to
## report: they hold for a dwell computed from the length of the line, and any
## key or click ends them early.
##
## Layer TUTORIAL (150) sits ABOVE the journal, because two of its steps are read
## with the book open, and PROCESS_MODE_ALWAYS keeps the strip animating while
## the journal holds get_tree().paused — same trick as PauseMenu and FieldJournal.
##
## Runs on EVERY run (no persistence): this is a vertical slice that gets demoed
## from a cold boot repeatedly, and a first-run flag in user://settings.cfg would
## make the common case the untested one. The skip button on every panel is what
## makes that acceptable — and because it sits under the strip for the whole
## FTUE, and ending the FTUE cannot be undone, it is a HOLD rather
## than a click: a fill sweeps across it while the button is down and fires at
## the far edge, draining back if released. `pressed` is never connected.

const GROUP: StringName = &"tutorial"

## Clear air between a caption (a plant being named) and the top of the strip.
const _CAPTION_GAP: float = 3.0

## The "un frailejón crece cerca" step pulses the nearest frailejón toward
## white: this far at the top of the pulse (never flat white, which would read
## as the build flash), over this period.
const _PULSE_MAX: float = 0.35
const _PULSE_PERIOD: float = 2.2

## Beat between "you did it" and the next line appearing. Long enough to read as
## a response to the action rather than as a jump cut.
const _ADVANCE_DELAY: float = 0.45

## No line leaves the screen before this many seconds, however fast the player
## satisfies it. Several steps can be completed by an action already in flight —
## a click mid-fade dispatches a path, the journal opens on a key held from the
## step before — and a line that appears and vanishes inside a few frames reads
## as a flicker rather than as instruction. Applies to the narrative's
## click-to-continue too, so a player mashing through the opening still sees
## every line.
const _MIN_ON_SCREEN: float = 2.5

## Narrative dwell = floor + per-character, clamped. Per-character rather than a
## flat number because Spanish runs ~25% longer than English and would otherwise
## be given the same time to read a longer line; this makes the two locales pace
## themselves. 20 chars/second is a slow-ish read, which is what a line you see
## once should get; the ceiling is there because three lines at the floor plus
## per-char is already ~20 s of prose before the player is asked to do anything,
## and that is the budget.
const _DWELL_FLOOR: float = 2.4
const _DWELL_PER_CHAR: float = 0.05
const _DWELL_CEILING: float = 8.0

# --- The fire arc -----------------------------------------------------------
#
# After the build step the FTUE goes quiet, the player walks the mountain for a
# while, and then a fire starts somewhere they can't see. The screen-edge aura
# (FireAuraOverlay) is already in the game and already points at off-screen
# fires; this arc exists to make the player meet it once, deliberately, before
# a real fire does it for them.

## How long the strip stays gone before the fire starts. Long enough to stop
## reading as part of the tutorial's rhythm and start reading as play — the
## player has to have LOOKED AWAY from the bottom of the screen for the aura to
## be the thing that gets their attention back.
const _ROAM_SECONDS: float = 12.0

# Ordered. `key` is a TRANSLATION KEY — it is assigned to Label.text verbatim so
# the line re-translates itself if the locale changes mid-step (see CLAUDE.md:
# a `tr()`-ed string would freeze that label in one language).
#
# A step with "narrative": true has no completion signal and teaches no verb; it
# is the park talking. They bracket the instructions rather than interleave with
# them — prose between two things you are being asked to do reads as an
# interruption, prose before the first and after the last reads as a frame.
#
# "grants" is the verb the step TEACHES, and the game does not accept that verb
# until this step is on screen (TutorialGate). The mask is cumulative over every
# step shown so far, so nothing that has been taught is ever taken away again —
# and the opening narrative, granting nothing, means the run starts with the
# player able to read and nothing else.
#
# "kind" names the completion wiring (_connect_step_signal) and defaults to the
# id. It exists because the plant and the ladder go through the same verbs
# twice — discover, shop, close, build — and ids have to stay unique.
#
# "sells" is what the shop may sell from this step on (TutorialGate
# .restrict_purchases), cumulative like "grants". The token budget is exact — a
# frailejón, then a ladder — so buying anything else on the way spends the
# ladder's money. `_FRAILEJON` stands for whichever Espeletia this mountain has.
#
# "finds" on a discover step narrows what counts; without it, any species the
# codex has not seen before does.
const _FRAILEJON: StringName = &"@frailejon"

const _STEPS: Array[Dictionary] = [
	{"id": &"welcome", "key": "NARRATIVE_WELCOME", "narrative": true},
	{"id": &"charge", "key": "NARRATIVE_CHARGE", "narrative": true},
	# Two walks, not one. The first click is often a mis-click or a one-tile
	# nudge, and a player who has moved once has not yet learned that the
	# ground is a destination — the second one is where it becomes a verb.
	{
		"id": &"move", "key": "TUTORIAL_MOVE",
		"grants": TutorialGate.Action.MOVE, "repeat": 2, "click": &"left",
	},
	# The first right click the game accepts, and the menu it opens holds only
	# the magnifier (TutorialGate.Action.INSPECT). Specifically a frailejón: it
	# is the plant the shop will sell, and the one the generator placed nearby.
	{
		"id": &"discover", "key": "TUTORIAL_DISCOVER_FRAILEJON",
		"grants": TutorialGate.Action.INSPECT, "finds": _FRAILEJON, "click": &"right",
	},
	{"id": &"journal", "key": "TUTORIAL_JOURNAL", "grants": TutorialGate.Action.JOURNAL},
	# The bitácora tab only exists once something is identified, so this is the
	# first moment it can be shown. A player who already turned to it during the
	# journal step skips the line.
	{"id": &"bitacora", "key": "TUTORIAL_BITACORA", "click": &"left"},
	{
		"id": &"shop", "key": "TUTORIAL_SHOP_FRAILEJON",
		"grants": TutorialGate.Action.SHOP, "sells": _FRAILEJON,
	},
	# The way out of the journal is the one thing here a player cannot discover
	# by looking: the book covers the screen and its close affordances (Space
	# again, Esc, a click on the scrim) are all invisible. Its own step.
	{"id": &"close_journal", "key": "TUTORIAL_CLOSE_JOURNAL"},
	# `key` is the fallback; the real line is picked per bought type by
	# _step_key (see build_key_for).
	{
		"id": &"build", "key": "TUTORIAL_BUILD",
		"grants": TutorialGate.Action.BUILD, "click": &"right",
	},
	# The objective that says what discovery is FOR: the book sells only what
	# has been identified. Any new species counts, grasses included.
	{
		"id": &"discover_more", "kind": &"discover",
		"key": "TUTORIAL_DISCOVER_MORE", "click": &"right",
	},
	# The ladder half is "disabled" (2026-09-14): stepped over, and its "sells"
	# and "grants" never reach the gate. Delete the flag to bring it back.
	{
		"id": &"shop_ladder", "kind": &"shop",
		"key": "TUTORIAL_SHOP_LADDER", "sells": &"ladder", "disabled": true,
	},
	{
		"id": &"close_journal_ladder", "kind": &"close_journal",
		"key": "TUTORIAL_CLOSE_JOURNAL", "disabled": true,
	},
	{
		"id": &"build_ladder", "kind": &"build", "key": "TUTORIAL_BUILD",
		"click": &"right", "disabled": true,
	},
	# A ladder, a bridge and a fence are all TWO clicks: the right click above
	# only opens the ring, and picking the tool from it starts a placement that
	# a second, LEFT click has to land. Nothing on screen says so — the ghost
	# and the x marks appear and the player is holding a half-built thing — so
	# the second click gets its own line. Skipped whole when no placement is
	# open, which is what "placement_only" means.
	{
		"id": &"build_endpoint", "key": "TUTORIAL_ENDPOINT",
		"placement_only": true, "click": &"left",
	},
	# A held beat with NOTHING on screen. The verbs are all taught by now, the
	# strip is gone, and the player has the mountain to themselves for
	# _ROAM_SECONDS. It is the only step with no copy, and that is its content:
	# an FTUE that never lets go teaches the player to wait for the next line
	# instead of to look at the world. It also buys the distance the next step
	# needs — the fire is lit where the player ISN'T, and where that is depends
	# on where they wandered.
	{"id": &"roam", "key": "", "quiet": true},
	# The fire is already burning when this line appears (lit on the way out of
	# `roam`, so the screen-edge aura is up before the copy explains it). Both
	# fire steps are "fire_only": if no cell could be lit, the whole arc is
	# stepped over rather than pointing at a fire that isn't there.
	{"id": &"fire_follow", "key": "TUTORIAL_FIRE_FOLLOW", "fire_only": true, "click": &"left"},
	{"id": &"fire_douse", "key": "TUTORIAL_FIRE_DOUSE", "fire_only": true, "click": &"right"},
	{"id": &"closing", "key": "NARRATIVE_CLOSING", "narrative": true},
]

## Turn the whole FTUE off for a build (or a test scene) without deleting the node.
@export var enabled: bool = true

var _step: int = -1
var _running: bool = false
var _finished: bool = false
var _advancing: bool = false
## Seconds the current line has been up. Ticked in _process, which is
## PROCESS_MODE_ALWAYS, so it keeps running while the journal holds the tree
## paused — two steps are read inside that pause.
var _step_elapsed: float = 0.0
## How many times the current step's completion has fired, against its "repeat".
var _step_progress: int = 0
## Reading time of the narrative line that is up, in _step_elapsed's seconds.
var _dwell: float = 0.0
## The gate was shut ahead of the first line; see _process.
var _gate_shut: bool = false
## Completed, but held back by _MIN_ON_SCREEN. The step's signal is already
## disconnected at this point; only the hand-off is waiting.
var _completion_pending: bool = false

var _strip: TutorialStrip

## What the shop step bought, so the build step can name it. Empty until then.
var _bought_type: StringName = &""

## The scripted fire. Its cell is NO_CELL for "there isn't one" —
## which is both the state before the roam step ends AND the state after a
## failed search, and is what makes the two fire steps skip themselves.
var _fire := TutorialFire.new()

# Scene peers, resolved by group once the run is live.
var _click_to_move: ClickToMoveController
var _codex: SpeciesCodex
var _journal: FieldJournal
var _unlocks: UnlockState
var _traversal: TraversalPlacementController
var _pathfinder: Pathfinder
var _player: Player


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = UILayers.TUTORIAL
	add_to_group(GROUP)
	if not enabled:
		set_process(false)
		return
	_strip = TutorialStrip.new()
	_strip.skip_held_out.connect(skip)
	add_child(_strip)
	visible = false


# Three gates before the first line shows: the opening cinematic must be gone
# (TitleIntro hides the HUD for its duration and frees itself at the end, so its
# group emptying is the honest "the player has the world now" signal), the
# camera pan must have landed (it runs pan_additional_duration past the
# cinematic, and a line over a moving camera is read by nobody), and the run
# must actually be ACTIVE — RunController holds start_run() until the language
# gate is answered.
func _process(delta: float) -> void:
	if _finished:
		return
	if not _running:
		if SeasonManager.phase != SeasonManager.Phase.ACTIVE:
			return
		# From the start of the run, not from the first line: the seconds between
		# were enough to buy the shop step's plant before it could see the purchase,
		# and it then waited for it for good.
		if not _gate_shut:
			_gate_shut = true
			TutorialGate.restrict_to(0)
			TutorialGate.restrict_purchases([] as Array[StringName])
		if get_tree().get_nodes_in_group(&"title_intro").is_empty() \
				and not _opening_pan_active():
			_begin()
		return
	# Under the pause menu no line is being read.
	if not _advancing and not PauseMenu.is_blocking():
		_step_elapsed += delta
		if _completion_pending and _step_elapsed >= _MIN_ON_SCREEN:
			_completion_pending = false
			_advance()
		elif _is_narrative() and _step_elapsed >= _dwell:
			_complete_step()
		_tick_fire_follow()
	_strip.dock_at(_dock_target(), delta)
	_update_cues()
	_update_pulse()
	_strip.tick_skip_hold(delta)


# --- Staying out of the way, and pointing ------------------------------------

## Where the strip belongs: beside the open book (which side by spread, see
## TutorialStrip.dock_center), centred otherwise. Read per frame off the live page
## rects, which move with a window resize.
func _dock_target() -> float:
	var view_w: float = get_viewport().get_visible_rect().size.x
	if _journal != null and is_instance_valid(_journal) and _journal.is_open():
		return TutorialStrip.dock_center(view_w, _journal.spread() == &"bitacora",
				_journal.page_left_rect(), _journal.page_right_rect())
	return view_w * 0.5


## What the open book should point at for the current step. Nothing during a
## hand-off: the thing was just done.
func _update_cues() -> void:
	if _journal == null or not is_instance_valid(_journal):
		return
	var kind: StringName = &"" if (_advancing or _completion_pending) else _kind()
	var cue := _cue_for(kind, _journal.spread(),
			_expand_sells(_STEPS[_step]) if _step >= 0 and _step < _STEPS.size() else ([] as Array[StringName]))
	_journal.set_cue(cue["tab"], cue["entries"])


## `{tab, entries}` for a step kind on a spread. The bitácora step points at the
## tab while the book is still on resources. A shop step points at the tab back
## to resources while the book is on the bitácora, and at the entries it sells
## once the shop is showing. Pure, for the test.
static func _cue_for(kind: StringName, spread: StringName, sells: Array[StringName]) -> Dictionary:
	var tab: bool = false
	var entries: Array[StringName] = []
	match kind:
		&"bitacora":
			tab = spread != &"bitacora"
		&"shop":
			if spread == &"bitacora":
				tab = true
			else:
				entries = sells
	return {"tab": tab, "entries": entries}


## The frailejón the discover step's line is about, pulsing while it is up.
var _pulse_plant: Frailejon = null
## Searched once per showing of the step, so a map with no frailejón in reach
## doesn't walk the occupant registry every frame.
var _pulse_looked: bool = false


func _update_pulse() -> void:
	if _current_id() != &"discover" or _advancing or _completion_pending:
		_release_pulse()
		return
	if _pulse_plant == null or not is_instance_valid(_pulse_plant):
		if _pulse_looked:
			return
		_pulse_looked = true
		_pulse_plant = _closest_frailejon()
		if _pulse_plant == null:
			return
	# From 0, so it fades in with the line rather than popping on.
	var wave: float = 0.5 - 0.5 * cos(_step_elapsed / _PULSE_PERIOD * TAU)
	_pulse_plant.set_highlight(_PULSE_MAX * wave)


func _release_pulse() -> void:
	if _pulse_plant != null and is_instance_valid(_pulse_plant):
		_pulse_plant.set_highlight(0.0)
	_pulse_plant = null


## The Espeletia occupant nearest the player (Chebyshev), or null. Chosen once,
## when the line appears, and kept: re-picking as the player walks would hop
## the pulse between plants.
func _closest_frailejon() -> Frailejon:
	if _pathfinder == null or not is_instance_valid(_pathfinder) \
			or _player == null or not is_instance_valid(_player):
		return null
	var grid := _pathfinder.grid()
	if grid == null:
		return null
	var anchor: Vector2i = _player.current_cell
	var best: Frailejon = null
	var best_d: int = 0x7FFFFFFF
	for kind: StringName in ObjectRegistry.kinds():
		if not ObjectRegistry.is_espeletia(kind):
			continue
		var occupants: Dictionary = grid.occupants_of_kind(kind)
		for cell: Vector2i in occupants:
			var node := occupants[cell] as Frailejon
			if node == null:
				continue
			var d: int = TileGrid.chebyshev(cell, anchor)
			if d < best_d:
				best_d = d
				best = node
	return best


## How far up from the bottom of the screen a caption has to sit to clear the
## strip, in pixels; 0 while there is no strip (not running, or the quiet
## step). Read by TileInteractionController's toast. Off the strip's LAYOUT
## rect, not its alpha, so a hand-off fade between two lines doesn't drop the
## caption and lift it straight back.
func caption_floor() -> float:
	if not _running or _strip == null or _is_quiet():
		return 0.0
	return get_viewport().get_visible_rect().size.y \
			- _strip.panel_top() + _CAPTION_GAP


func _clear_cues() -> void:
	if _journal != null and is_instance_valid(_journal):
		_journal.set_cue(false, [] as Array[StringName])
	_release_pulse()


## The follow step is the FTUE's ONE polled completion, and the exception proves
## the rule the rest of the table follows: "the fire is on screen now" is not an
## event any system in this game emits — it is a relationship between a camera
## that moves continuously and a cell that doesn't. There is nothing to connect
## to, so it is read, once a frame, off the same canvas transform
## FireAuraOverlay projects its fires with.
##
## It also covers the fire going out from under the step (rain, or a douse the
## player somehow landed early): the arc is dropped rather than left asking the
## player to walk to a fire that isn't burning.
func _tick_fire_follow() -> void:
	if _current_id() != &"fire_follow" or not _fire.is_lit():
		return
	if not FireManager.is_burning(_fire.cell):
		_fire.cell = Pathfinder.NO_CELL
		_complete_step()
		return
	if _fire.is_on_screen():
		_complete_step()


# --- Lifecycle --------------------------------------------------------------

## No player (tests, tool scenes) counts as landed, so the gate never wedges.
func _opening_pan_active() -> bool:
	var player := get_tree().get_first_node_in_group(&"player") as Player
	return player != null and player.camera.is_panning()


func _begin() -> void:
	_running = true
	visible = true
	_resolve_peers()
	_strip.fade_skip_in()
	_show_step(0)


func _show_step(index: int) -> void:
	if _finished:
		return
	_step = index
	if _step >= _STEPS.size():
		_finish()
		return
	# A step that doesn't apply is stepped over, not shown empty. Looped rather
	# than recursed only so a table of nothing-but-inapplicable steps ends the
	# FTUE instead of the stack.
	while _step < _STEPS.size() and not _step_applies():
		_step += 1
	if _step >= _STEPS.size():
		_finish()
		return
	_advancing = false
	_step_elapsed = 0.0
	_step_progress = 0
	_completion_pending = false
	_pulse_looked = false
	TutorialGate.restrict_to(_granted_mask())
	TutorialGate.restrict_purchases(_granted_purchases())
	_strip.show_line(_step_key(), click_tag())
	_connect_step_signal()
	# A quiet step fades the strip AWAY and leaves it away — it has no copy, and
	# an empty panel sitting at the bottom of the screen is worse than no panel.
	# The skip button stays: the FTUE is still running, gate and all.
	_strip.fade_to(0.0 if _is_quiet() else 1.0)
	if _is_narrative():
		_dwell = _reading_time(tr(_step_key()))
		# The narrative is the coordinator talking: voice it (CoordinatorVoice).
		get_tree().call_group(CoordinatorVoice.GROUP, &"say", tr(_step_key()))
	elif _is_quiet():
		_arm_roam_timer()


## The mouse button the current step asks for, or `&""` for the steps that ask
## for a key (the journal is Space) or for nothing at all (the narrative).
func click_tag() -> StringName:
	if _step < 0 or _step >= _STEPS.size():
		return &""
	return _STEPS[_step].get("click", &"")


## Everything granted by the current step and every step before it. Recomputed
## rather than accumulated, so the mask is a pure function of where the FTUE is.
func _granted_mask() -> int:
	var mask: int = 0
	for i: int in mini(_step + 1, _STEPS.size()):
		if _STEPS[i].has("grants") and not _is_disabled(_STEPS[i]):
			mask |= TutorialGate.bit(_STEPS[i]["grants"])
	return mask


## Every id the shop may sell at the current step: the "sells" of this step and
## every step before it, with `_FRAILEJON` expanded. Cumulative for the same
## reason as the mask — a frailejón the player was told to buy stays buyable.
func _granted_purchases() -> Array[StringName]:
	var ids: Array[StringName] = []
	for i: int in mini(_step + 1, _STEPS.size()):
		if not _is_disabled(_STEPS[i]):
			ids.append_array(_expand_sells(_STEPS[i]))
	return ids


## A step switched off in the table: never shown, and grants and sells nothing.
static func _is_disabled(step: Dictionary) -> bool:
	return bool(step.get("disabled", false))


## One step's "sells", with `_FRAILEJON` expanded; empty for a step with none.
static func _expand_sells(step: Dictionary) -> Array[StringName]:
	var ids: Array[StringName] = []
	if not step.has("sells"):
		return ids
	var sells: StringName = step["sells"]
	if sells == _FRAILEJON:
		for kind: StringName in ObjectRegistry.kinds():
			if ObjectRegistry.is_espeletia(kind):
				ids.append(kind)
	else:
		ids.append(sells)
	return ids


## What a step's completion is wired to: its "kind", else its id.
func _kind() -> StringName:
	if _step < 0 or _step >= _STEPS.size():
		return &""
	return _STEPS[_step].get("kind", _STEPS[_step]["id"])


## Whether the current step has anything to say right now. Two steps can answer
## no. The second-click step exists for the traversals, and asking a player who
## just planted a frailejon to "click one of the x marks" would point at nothing
## — read off the placement controller's live state rather than off
## `_bought_type`, because what decides whether a second click is coming is
## whether a placement is actually open. The two fire steps answer no when no
## fire could be lit at all: a generator that dealt no reachable grass in range,
## or a player boxed in by rock and water.
##
## Deliberately NOT "and the fire is still burning" — a step's applicability is
## decided once, when it is shown, and a fire that goes out later is handled
## where it happens (_tick_fire_follow for the follow step, the douse step's own
## signals for the douse). Folding a live world query in here would also make
## the step unrenderable by preview_tutorial_strip.gd, which has no fire.
##
## Three more are already done when they come up. A discover step whose find is
## already in the codex (the player identified a second species while looking
## for the frailejón), and the bitácora step when the book is already turned to
## it. Each asks its live peer, and a missing peer (the preview tool) means the
## step shows.
func _step_applies() -> bool:
	var step: Dictionary = _STEPS[_step]
	if _is_disabled(step):
		return false
	if bool(step.get("placement_only", false)):
		return _traversal != null and _traversal.is_placing()
	if bool(step.get("fire_only", false)):
		return _fire.is_lit()
	match _kind():
		&"discover":
			if _codex == null or not is_instance_valid(_codex):
				return true
			var known: PackedStringArray = _codex.known_ids()
			if step.get("finds", &"") == _FRAILEJON:
				for id: String in known:
					if ObjectRegistry.is_espeletia(StringName(id)):
						return false
				return true
			# "Another" species: the frailejón is one, so two means done. Plants
			# only: the line asks for one, and an animal sells nothing.
			var plants: int = 0
			for id: String in known:
				if ObjectRegistry.plant_for(StringName(id)) != null:
					plants += 1
			return plants < 2
		# A find raises the book on its page by itself, so both are normally done
		# before they come up; they show when the player shut it at once.
		&"journal":
			return not _book_is_up()
		# Shut during the hand-off from the shop: `closed` has been and gone.
		&"close_journal":
			return _journal == null or _book_is_up()
		&"bitacora":
			return _journal == null \
					or not (_journal.is_up() or _journal.spread() == &"bitacora")
	return true


func _is_narrative() -> bool:
	return _step >= 0 and _step < _STEPS.size() \
			and bool(_STEPS[_step].get("narrative", false))


## A step with no copy, whose content is the absence of the strip.
func _is_quiet() -> bool:
	return _step >= 0 and _step < _STEPS.size() \
			and bool(_STEPS[_step].get("quiet", false))


## The id of the step on screen, or `&""` outside the table.
func _current_id() -> StringName:
	if _step < 0 or _step >= _STEPS.size():
		return &""
	return _STEPS[_step]["id"]


## A narrative line has no action to wait on, so it waits on the clock instead —
## reading time for the TRANSLATED line, so the longer Spanish gets longer.
static func _reading_time(line: String) -> float:
	return clampf(_DWELL_FLOOR + line.length() * _DWELL_PER_CHAR,
			_DWELL_FLOOR, _DWELL_CEILING)


## Complete the quiet step in _ROAM_SECONDS of PLAY: the book is up on the last find
## when it begins. Bound to the step INDEX, so a timer that outlives its step can't
## complete whatever is up when it lands.
func _arm_roam_timer() -> void:
	var timer := get_tree().create_timer(_ROAM_SECONDS, false)
	timer.timeout.connect(_on_roam_elapsed.bind(_step))


func _on_roam_elapsed(index: int) -> void:
	if _step == index:
		_complete_step()


## Any key or click ends a narrative line early. Deliberately does NOT consume
## the event: the FTUE never takes input away from the game, and the click that
## skips the last narrative line is also the click that starts the walk the next
## step is about to ask for.
##
## _unhandled_input, not _input, so a press on the skip button (a Control, which
## eats GUI input before this stage) doesn't also advance the line. The cost is
## an ORDER dependency: unhandled input propagates bottom-up, and
## ClickToMoveController DOES consume the click — so `Tutorial` has to sit after
## it in gameplay_base.tscn to see one at all. `test_tutorial.gd` asserts that.
func _unhandled_input(event: InputEvent) -> void:
	if not _running or not _is_narrative():
		return
	# ANY key advances a line, and this layer is PROCESS_MODE_ALWAYS — so without
	# this, every keystroke aimed at the pause menu would also burn an FTUE line
	# the player never read. The journal's pause is a different case and stays
	# live: two steps are read inside it.
	if PauseMenu.is_blocking():
		return
	if event.is_action(&"pause"):
		return
	# The wheel is a mouse button too, and is no answer to a line.
	var click := event as InputEventMouseButton
	var pressed: bool = (event is InputEventKey and event.is_pressed() and not event.is_echo()) \
			or (click != null and click.pressed
			and click.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT])
	if pressed:
		_complete_step()


## The build step's line for one type, or "" for a type with none of its own. A ladder
## and a fence are told apart by nothing the player has seen yet, and "right click a
## tile" teaches neither, so each line names what the thing is FOR and where it goes.
static func build_key_for(type: StringName) -> String:
	var item := ItemRegistry.item_for(type)
	return String(item.build_hint_key) if item != null else ""


## The second-click line for one type, or "" for a type placed with a single click. Each
## says what the x marks MEAN for that structure, which the marks themselves can't: the
## ladder's are landings on top of the ledge, the bridge's are the far bank, the fence's
## are the end of the run.
static func endpoint_key_for(type: StringName) -> String:
	var structure := ItemRegistry.structure_for(type)
	return String(structure.endpoint_hint_key) if structure != null else ""


## The translation key for the current step. Only the build steps vary: they
## name the type the shop step before them bought, falling back to the generic
## line if the player somehow reached one having bought something unlisted.
func _step_key() -> String:
	var step: Dictionary = _STEPS[_step]
	# The shop is in the book: with it shut, the line says how to open it.
	if _kind() == &"shop" and _journal != null and not _book_is_up():
		return "TUTORIAL_JOURNAL"
	if _kind() == &"build" and not build_key_for(_bought_type).is_empty():
		return build_key_for(_bought_type)
	if _kind() == &"build_endpoint" and not endpoint_key_for(_bought_type).is_empty():
		return endpoint_key_for(_bought_type)
	return String(step["key"])


func _book_is_up() -> bool:
	return _journal != null and is_instance_valid(_journal) and _journal.is_up()


## The shop step's line depends on whether the book is open (_step_key).
func _on_book_moved() -> void:
	if _running and not _advancing and _kind() == &"shop":
		_strip.show_line(_step_key(), click_tag())


## Called from the step's completion signal (or its dwell timer). Two things can
## still hold the line on screen: a "repeat" count not yet reached, and the
## _MIN_ON_SCREEN floor. The signal is disconnected as soon as the count IS
## reached, so a second click / a second purchase during the wait or the hand-off
## beat can't double-advance.
func _complete_step() -> void:
	if _advancing or _completion_pending or not _running:
		return
	_step_progress += 1
	if _step_progress < int(_STEPS[_step].get("repeat", 1)):
		return
	_disconnect_step_signal()
	if _step_elapsed < _MIN_ON_SCREEN:
		_completion_pending = true
		return
	_advance()


## The hand-off: fade this line out, and bring the next one up after a beat.
func _advance() -> void:
	_advancing = true
	_strip.fade_to(0.0)
	# Light the fire on the way OUT of the roam step rather than on the way into
	# the step that talks about it: the aura then comes up during the hand-off
	# beat, so the glow is already on the edge of the screen when the line
	# explaining it appears. The other order has the player reading about a fire
	# that starts a moment later, which reads as the tutorial causing it.
	if _current_id() == &"roam":
		_fire.light(_pathfinder, _player)
	var next: int = _step + 1
	# process_always so the beat still elapses when the step that just completed
	# left the tree paused (opening the journal does exactly that).
	var timer := get_tree().create_timer(_ADVANCE_DELAY + TutorialStrip.FADE, true)
	timer.timeout.connect(_show_step.bind(next))


func _finish() -> void:
	_finished = true
	_running = false
	_disconnect_step_signal()
	_clear_cues()
	TutorialGate.release()
	set_process(false)
	# Free rather than hide: nothing here has a second act, and a live
	# PROCESS_MODE_ALWAYS Control that redraws every frame is not free.
	queue_free()


## The gate is a static, so it outlives this node. Reopening it here rather than
## only in _finish covers every other way the controller can leave: a scene
## change mid-FTUE, a restart from the pause menu, a preview tool tearing the
## strip down between states. None of those should leave the next run unable to
## walk.
func _exit_tree() -> void:
	TutorialGate.release()
	_clear_cues()


## The skip button, and the public way for anything else to end the FTUE.
func skip() -> void:
	if _finished:
		return
	_finish()


# --- Step completion wiring -------------------------------------------------
#
# One signal per step, each one the game's own report that the action happened —
# no polling, no proximity guessing.

func _connect_step_signal() -> void:
	match _kind():
		&"move":
			if _click_to_move != null:
				_click_to_move.path_dispatched.connect(_on_moved)
		&"discover":
			if _codex != null:
				_codex.discovered.connect(_on_discovered)
		&"bitacora":
			if _journal != null:
				_journal.spread_changed.connect(_on_spread_changed)
		&"journal":
			if _journal != null:
				_journal.opened.connect(_complete_step)
		&"shop":
			if _unlocks != null:
				_unlocks.unlock_changed.connect(_on_unlocked)
		&"close_journal":
			if _journal != null:
				_journal.closed.connect(_complete_step)
		&"build":
			# Two exits, whichever comes first. A traversal leaves this step by
			# OPENING its second click (nothing is paid for yet); a frailejon
			# never opens one and leaves by being paid for. _complete_step
			# disconnects both, so the loser can't fire into the next step.
			if _unlocks != null:
				_unlocks.placement_paid.connect(_on_placed)
			if _traversal != null:
				_traversal.placement_began.connect(_on_placement_began)
		&"build_endpoint":
			if _unlocks != null:
				_unlocks.placement_paid.connect(_on_placed)
			# Escape or a right-click drops the placement without building. The
			# line asking for the second click has to come down with it, so the
			# step rewinds to the one that opens the ring rather than waiting on
			# a click the player can no longer make.
			if _traversal != null:
				_traversal.placement_ended.connect(_on_placement_ended)
		&"fire_douse":
			# Two exits again, and only one of them is the lesson. `extinguished`
			# is the player's bucket (and rain, which is the same outcome from the
			# player's side: the fire is out and the line must come down).
			# `tile_burned` is the fire finishing its tile — it cannot happen
			# inside four minutes at TutorialFire.FUEL, but a step whose only exit is an
			# action on an object that can cease to exist is a strip that hangs.
			FireManager.tile_extinguished.connect(_on_fire_gone)
			FireManager.tile_burned.connect(_on_fire_burned)
			# The fire can also have gone out during the hand-off beat, in the
			# gap between the follow step's last poll and this connection —
			# rain, at the wrong second. Deferred so the step is fully shown
			# before it completes (and so _MIN_ON_SCREEN still applies), and
			# harmless outside a live run, where _complete_step returns on
			# `_running`.
			if not FireManager.is_burning(_fire.cell):
				call_deferred(&"_complete_step")


func _disconnect_step_signal() -> void:
	if _step < 0 or _step >= _STEPS.size():
		return
	match _kind():
		&"move":
			if _click_to_move != null and _click_to_move.path_dispatched.is_connected(_on_moved):
				_click_to_move.path_dispatched.disconnect(_on_moved)
		&"discover":
			if _codex != null and _codex.discovered.is_connected(_on_discovered):
				_codex.discovered.disconnect(_on_discovered)
		&"bitacora":
			if _journal != null and _journal.spread_changed.is_connected(_on_spread_changed):
				_journal.spread_changed.disconnect(_on_spread_changed)
		&"journal":
			if _journal != null and _journal.opened.is_connected(_complete_step):
				_journal.opened.disconnect(_complete_step)
		&"shop":
			if _unlocks != null and _unlocks.unlock_changed.is_connected(_on_unlocked):
				_unlocks.unlock_changed.disconnect(_on_unlocked)
		&"close_journal":
			if _journal != null and _journal.closed.is_connected(_complete_step):
				_journal.closed.disconnect(_complete_step)
		&"build":
			if _unlocks != null and _unlocks.placement_paid.is_connected(_on_placed):
				_unlocks.placement_paid.disconnect(_on_placed)
			if _traversal != null and _traversal.placement_began.is_connected(_on_placement_began):
				_traversal.placement_began.disconnect(_on_placement_began)
		&"build_endpoint":
			if _unlocks != null and _unlocks.placement_paid.is_connected(_on_placed):
				_unlocks.placement_paid.disconnect(_on_placed)
			if _traversal != null and _traversal.placement_ended.is_connected(_on_placement_ended):
				_traversal.placement_ended.disconnect(_on_placement_ended)
		&"fire_douse":
			if FireManager.tile_extinguished.is_connected(_on_fire_gone):
				FireManager.tile_extinguished.disconnect(_on_fire_gone)
			if FireManager.tile_burned.is_connected(_on_fire_burned):
				FireManager.tile_burned.disconnect(_on_fire_burned)


func _on_moved(_cells: Array) -> void:
	_complete_step()


func _on_placement_began(_kind: StringName) -> void:
	_complete_step()


## The placement closed. On `built` this step has already been completed by
## `placement_paid` (which fires first, inside the same click) and this
## connection is gone; reaching here means it was abandoned, so the FTUE goes
## back to the line that opens the ring.
func _on_placement_ended(_kind: StringName, built: bool) -> void:
	if built or _advancing or _completion_pending or not _running:
		return
	_disconnect_step_signal()
	_show_step(_step - 1)


## Only a purchase the step asked for counts. The gate already refuses anything
## else, so this is the second half of that claim, not the first.
func _on_unlocked(type: StringName) -> void:
	if not TutorialGate.allows_purchase(type):
		return
	_bought_type = type
	_complete_step()


## A species the codex had not seen. `codex.discovered` never fires for a
## re-inspection, so on the open-ended step any emission is a new species.
func _on_discovered(species: StringName) -> void:
	if _STEPS[_step].get("finds", &"") == _FRAILEJON \
			and not ObjectRegistry.is_espeletia(species):
		return
	if ObjectRegistry.plant_for(species) == null:
		return
	_complete_step()


func _on_spread_changed(spread: StringName) -> void:
	if spread == &"bitacora":
		_complete_step()


## Only what the shop step sold counts: a type owned from the start
## (StructureData.starts_unlocked) is in the same ring, and placing one is not the
## lesson.
func _on_placed(type: StringName, _count: int) -> void:
	if _bought_type != &"" and type != _bought_type:
		return
	_complete_step()


## Any fire went out, not only the scripted one — a player who found a second
## fire and doused that instead has learned the verb the step is teaching, and
## refusing to advance because they aimed at the wrong flame would be pedantry.
func _on_fire_gone(_cell: Vector2i) -> void:
	_complete_step()


func _on_fire_burned(cell: Vector2i, _coord: Vector2i, _layer: TileMapLayer) -> void:
	# Only the scripted fire finishing counts: any OTHER tile burning out is a
	# fire the player hasn't been asked about.
	if cell == _fire.cell:
		_complete_step()


# --- Peers ------------------------------------------------------------------

func _resolve_peers() -> void:
	var tree := get_tree()
	_click_to_move = tree.get_first_node_in_group(ClickToMoveController.GROUP_NAME) as ClickToMoveController
	_codex = tree.get_first_node_in_group(SpeciesCodex.GROUP) as SpeciesCodex
	_journal = tree.get_first_node_in_group(&"journal") as FieldJournal
	if _journal != null:
		_journal.opened.connect(_on_book_moved)
		_journal.closed.connect(_on_book_moved)
	_unlocks = tree.get_first_node_in_group(UnlockState.GROUP) as UnlockState
	_traversal = tree.get_first_node_in_group(TraversalPlacementController.GROUP_NAME) as TraversalPlacementController
	# The fire arc's two: where the player is standing, and what a cell's world
	# position and altitude are. Resolved here with the rest even though they are
	# not needed until the roam step ends — one lookup point is easier to keep
	# honest than two, and both nodes exist for the whole run.
	_pathfinder = tree.get_first_node_in_group(Pathfinder.GROUP_NAME) as Pathfinder
	_player = tree.get_first_node_in_group(&"player") as Player
