class_name ToolStage
extends RefCounted

## What every preview, benchmark and profile tool does to a loaded map before it
## can look at or time anything: wait for the world, take the weather off, point
## the camera. The picture side is ToolShot, the command line ToolArgs.
##
## Autoloads need no setting up. The engine adds them to a `--script` main loop
## before _initialize runs; what does not exist is their NAME, because the tool
## itself is compiled earlier. Reach them as root.get_node(^"/root/TimeManager"),
## and load() any script that names one instead of referring to its class.


## Waits for generation to stop replacing the pathfinder's grid. Ask once a frame.
class GridWatch:
	## The grid is rebuilt more than once while a map loads; this many frames
	## without a new one means it is done.
	const STABLE_FRAMES: int = 90

	var _stamp: int = 0
	var _stable: int = 0

	func settled(pathfinder: Pathfinder) -> bool:
		var grid: TileGrid = pathfinder.grid() if pathfinder != null else null
		if grid == null:
			return false
		if grid.get_instance_id() != _stamp:
			_stamp = grid.get_instance_id()
			_stable = 0
			return false
		_stable += 1
		return _stable >= STABLE_FRAMES


static func pathfinder(tree: SceneTree) -> Pathfinder:
	return tree.get_first_node_in_group(&"pathfinder") as Pathfinder


## Leaves only the painted world: no title, HUD, rain, fog, night tint, cursor or
## loading screen. `hide_player` also takes away the player and the effects, for
## tools whose subject they could be standing on.
static func strip_atmosphere(map: Node, hide_player: bool = true) -> void:
	# Recursive lookups: some of these sit under the map's own subtrees, and a
	# shallow one finds nothing without an error, which reads as "already off".
	for name: String in ["TitleIntro", "RainLayer", "PostProcessLayer", "HUD", "FireAuraLayer",
			"PauseMenu", "FieldJournal", "BackgroundLayer", "UXOverlay"]:
		var n := map.find_child(name, true, false)
		if n != null:
			n.set(&"visible", false)
	for name: String in ["DayNightController", "AltitudeFogController"]:
		var n := map.find_child(name, true, false)
		if n != null:
			n.free()
	# The two controllers tint these nodes, and freeing them leaves the last tint.
	for n: CanvasModulate in map.find_children("*", "CanvasModulate", true, false):
		n.color = Color.WHITE
	for n: TileMapLayer in map.find_children("*", "TileMapLayer", true, false):
		n.modulate = Color.WHITE
	# Parented to the root, covers the screen, and lingers longer than a tool waits.
	# Hidden, not freed: ProceduralWorld is still awaiting its fade.
	for n: CanvasLayer in map.get_tree().root.find_children("*", "LoadingOverlay", true, false):
		n.visible = false
	if hide_player:
		for name: String in ["Player", "VFXContainer"]:
			var n := map.find_child(name, true, false) as CanvasItem
			if n != null:
				n.visible = false


## The Camera2D that is showing the scene, or null.
static func current_camera(node: Node) -> Camera2D:
	if node is Camera2D and (node as Camera2D).is_current():
		return node as Camera2D
	for child in node.get_children():
		var found := current_camera(child)
		if found != null:
			return found
	return null


## Centres the current camera on a cell, `raise` pixels above its surface.
static func aim(pf: Pathfinder, cell: Vector2i, raise: float = 0.0) -> void:
	var cam := current_camera(pf.get_tree().root)
	if cam == null:
		push_warning("ToolStage: no current Camera2D; the framing is whatever the map set.")
		return
	cam.position_smoothing_enabled = false
	cam.global_position = pf.cell_visual_center(cell) - Vector2(0.0, raise)


## By type: visitors are deliberately not in a group (ObjectPainter's regenerate
## sweep frees group members under World).
static func live_visitors(map: Node) -> Array[Visitor]:
	var out: Array[Visitor] = []
	for n in map.find_children("*", "Node2D", true, false):
		if n is Visitor:
			out.append(n as Visitor)
	return out


## The field journal, open, without its slide-in or the dimmed world behind it.
## Not before its _ready, which parks the book off screen: a node added in
## _initialize gets _ready on the first frame.
static func open_journal(journal: CanvasLayer) -> void:
	journal.visible = true
	var book := journal.get_node(^"Book") as Control
	book.offset_top = 0.0
	book.offset_bottom = 0.0
	(journal.get_node(^"Dim") as ColorRect).modulate.a = 0.0
