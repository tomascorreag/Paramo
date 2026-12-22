extends GutTest

# The seam between the build verbs and TraversalPlacementController: every verb
# has a blueprint, and a blueprint hands over structures in the shape their own
# class expects. The placement rules are tested on Bridge, Ladder and Fence.

const LOW := Vector2i(1, 1)
const HIGH := Vector2i(1, 0)

var pf: Pathfinder


func before_each() -> void:
	pf = Pathfinder.new()
	pf._grid = TileGrid.new()  # no layers here, so rebuild() never makes one
	add_child_autofree(pf)
	_ground(LOW, 0)
	_ground(HIGH, 2)


func _ground(cell: Vector2i, alt: int) -> void:
	pf._grid._test_put(cell, CellData.make_walkable(null, &"FLAT", Vector2i.ZERO, alt, alt))


func _structures(blueprint: TraversalBlueprint, from: Vector2i, to: Vector2i) -> Array[Traversal]:
	var out := blueprint.structures(PlacementSite.new(pf, from), to, StructurePlacer.new(null))
	for structure in out:
		autofree(structure)
	return out


func test_every_build_verb_has_exactly_one_blueprint() -> void:
	var controller := TraversalPlacementController.new()
	autofree(controller)
	var offered: Array[StringName] = []
	for action: TileAction in TileInteractionController._all_actions():
		if action is ActionBuildTraversal:
			offered.append(action.unlock_id)
	var known: Array[StringName] = []
	for blueprint: TraversalBlueprint in controller._blueprints:
		known.append(blueprint.kind)
	assert_eq(offered, known)


func test_verbs_have_unique_ids() -> void:
	var seen: Dictionary = {}
	for action: TileAction in TileInteractionController._all_actions():
		assert_false(seen.has(action.id), "%s is registered twice" % action.id)
		seen[action.id] = true


func test_a_ladder_stands_on_its_foot_whichever_end_was_clicked() -> void:
	for ends: Array in [[LOW, HIGH], [HIGH, LOW]]:
		var ladder := _structures(LadderBlueprint.new(), ends[0], ends[1])[0] as Ladder
		assert_eq(ladder.origin_cell, LOW)
		assert_eq(ladder.base_altitude, 0)


func test_a_fence_run_is_one_node_per_cell_in_order() -> void:
	var run := _structures(FenceBlueprint.new(), Vector2i(0, 0), Vector2i(0, 3))
	assert_eq(run.map(func(f: Traversal) -> Vector2i: return f.occupied_cells()[0]),
			[Vector2i(0, 0), Vector2i(0, 1), Vector2i(0, 2), Vector2i(0, 3)])
	assert_eq(run.size(), FenceBlueprint.new().span(PlacementSite.new(pf, Vector2i.ZERO), Vector2i(0, 3)))


func test_only_a_structure_that_fills_its_cells_keeps_the_builder_off_them() -> void:
	var site := PlacementSite.new(pf, LOW)
	assert_true(LadderBlueprint.new().keep_clear(site, HIGH).is_empty())
	assert_eq(FenceBlueprint.new().keep_clear(site, LOW), [LOW] as Array[Vector2i])


func test_block_around_is_the_square_and_chebyshev_its_radius() -> void:
	var block := TileGrid.block_around(LOW)
	assert_eq(block.size(), 9)
	assert_eq(block[0], Vector2i(0, 0), "row by row from the top left")
	for cell in block:
		assert_eq(TileGrid.chebyshev(cell, LOW), 0 if cell == LOW else 1)
