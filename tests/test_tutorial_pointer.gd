extends GutTest

# What the FTUE marks in the world (scripts/ui/tutorial_pointer.gd), on the handcrafted
# tileset test map, which carries the full gameplay_base stack.

const SCENE: String = "res://scenes/tools/tileset_test.tscn"

var _map: Node
var _pf: Pathfinder
var _player: Player
var _pointer: TutorialPointer


func before_each() -> void:
	_map = load(SCENE).instantiate()
	add_child_autofree(_map)
	await wait_frames(25)
	_pf = get_tree().get_first_node_in_group(Pathfinder.GROUP_NAME) as Pathfinder
	_player = get_tree().get_first_node_in_group(&"player") as Player
	_pointer = TutorialPointer.new()
	_pointer.pathfinder = _pf
	_pointer.player = _player
	_pointer.overlay = get_tree().get_first_node_in_group(UXOverlay.GROUP_NAME) as UXOverlay
	_pointer.codex = autofree(SpeciesCodex.new()) as SpeciesCodex


func _point(target: StringName, seconds: float = 0.8) -> void:
	for i: int in roundi(seconds / 0.05):
		_pointer.point_at(target, Pathfinder.NO_CELL, Rect2(), 0.05)


func _plant(kind: StringName, cell: Vector2i) -> Frailejon:
	var plant := ObjectPainter.plant_scene().instantiate() as Frailejon
	plant.cell = cell
	plant.data = ObjectRegistry.plant_for(kind)
	_map.find_child("World", true, false).add_child(plant)
	plant.global_position = _pf.cell_to_world(cell)
	return plant


# The free cells round the player, nearest first.
func _free_cells() -> Array[Vector2i]:
	var costs := _pf.walk_costs_from(_player.current_cell, 6.0)
	var out: Array[Vector2i] = []
	for c: Vector2i in costs:
		if c != _player.current_cell and _pf.is_walkable(c) and _pf.grid().occupant_at(c) == null:
			out.append(c)
	out.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return costs[a] < costs[b])
	return out


func test_ground_is_marked_where_something_can_be_planted() -> void:
	_point(TutorialPointer.OPEN_GROUND)
	var first := _pointer.cell()
	assert_true(_free_cells().has(first), "an open tile a short walk away: %s" % first)
	var outline := _pointer._ring
	assert_true(is_instance_valid(outline) and outline.visible)
	assert_eq(outline.color, Palette.ACCENT)
	_plant(&"frailejon", first)
	_point(TutorialPointer.OPEN_GROUND)
	assert_ne(_pointer.cell(), first, "taken now, so the mark moves on")
	assert_true(_free_cells().has(_pointer.cell()))
	_pointer.clear()
	await wait_frames(2)
	assert_eq(_pointer.cell(), Pathfinder.NO_CELL)
	assert_false(is_instance_valid(outline), "nothing is left on the ground")


func test_the_mark_is_a_circle_lying_on_the_tile() -> void:
	var ring := CellOutline.ring_pixels(Vector2i(100, 50))
	var bounds := Rect2i(ring.keys()[0] as Vector2i, Vector2i.ONE)
	for p: Vector2i in ring:
		bounds = bounds.merge(Rect2i(p, Vector2i.ONE))
		assert_true(ring.has(Vector2i(199 - p.x, p.y)) and ring.has(Vector2i(p.x, 99 - p.y)),
				"the same on both sides of the middle: %s" % p)
	assert_eq(bounds, Rect2i(84, 42, 32, 16), "as wide and as high as a tile")
	assert_false(ring.has(Vector2i(100, 50)), "hollow")
	# A tile's outline has its corners on the bounds' middles and its sides halfway in.
	assert_false(ring.has(Vector2i(92, 46)), "not the tile's own shape")


func test_the_walk_mark_is_a_real_walk() -> void:
	_point(TutorialPointer.WALK)
	assert_gte(_pf.walk_costs_from(_player.current_cell, 10.0).get(_pointer.cell(), 0.0) as float, 2.0)


func test_another_species_is_the_nearest_one_not_in_the_book() -> void:
	var free := _free_cells()
	assert_gt(free.size(), 4, "precondition: room for two plants")
	var known := _plant(&"frailejon", free[0])
	var unknown := _plant(&"hypericum", free[free.size() - 1])
	_pointer.codex.discover(&"frailejon")
	for kind: StringName in ObjectRegistry.kinds():
		if kind != &"hypericum" and ObjectRegistry.plant_for(kind) != null:
			_pointer.codex.discover(kind)
	_point(TutorialPointer.NEW_PLANT)
	assert_eq(_pointer.cell(), unknown.cell)
	assert_gt(unknown.highlight(), 0.0, "it pulses")
	assert_eq(known.highlight(), 0.0)
	_point(TutorialPointer.FRAILEJON)
	assert_eq(_pointer.cell(), known.cell, "the first find is a frailejón")
	assert_eq(unknown.highlight(), 0.0, "and the last mark is put out")
	_pointer.clear()
	assert_eq(known.highlight(), 0.0)
