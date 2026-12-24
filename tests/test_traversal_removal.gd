extends GutTest

const Grids := preload("res://tests/fixtures/grids.gd")

# ===========================================================================
# Removing a structure — what it costs the pathfinder
# ===========================================================================
#
# Pathfinder.rebuild() re-ingests every layer of every cell and measures 18.7 ms
# on level1: a dropped frame on one of the most interactive actions in the game.
# Most removals do not need it. A fence, a ladder and a rock all do their work
# through an OCCUPANT CLAIM (or a traversal edge) on the live TileGrid, and
# paint only tiles listed in TileGrid._DECORATIVE — so there is nothing to
# re-ingest and the graph merely needs announcing.
#
# The tell that this was wrong was an asymmetry: BUILDING a fence already used
# notify_graph_changed, while REMOVING one rebuilt. Identical state changes, two
# orders of magnitude apart.
#
# These tests guard the decision, not the timing: `changes_terrain()` is what
# routes a removal down the cheap or the correct-but-slow path, and the DEFAULT
# has to stay the slow one (a traversal whose deck really is terrain and which
# forgets to answer must come out un-crossable-but-slow, never invisible-to-
# pathfinding-but-fast).


class _PlainTraversal extends Traversal:
	pass


class _DecorativeTraversal extends Traversal:
	func changes_terrain() -> bool:
		return false


func test_base_traversal_defaults_to_the_safe_slow_answer() -> void:
	var t := _PlainTraversal.new()
	autofree(t)
	assert_true(t.changes_terrain(),
			"a traversal that does not answer must be treated as terrain-painting")


func test_fence_and_ladder_opt_into_the_cheap_path() -> void:
	var f := Fence.new()
	autofree(f)
	assert_false(f.changes_terrain(),
			"a fence paints FENCE_* which is in TileGrid._DECORATIVE")
	var l := Ladder.new()
	autofree(l)
	assert_false(l.changes_terrain(),
			"a ladder paints LADDER_* which is in TileGrid._DECORATIVE")


func test_bridge_still_declares_itself_terrain() -> void:
	var b := Bridge.new()
	autofree(b)
	assert_true(b.changes_terrain(),
			"a bridge deck IS ground the player stands on; it must be re-ingested")


# ---------------------------------------------------------------------------
# The behaviour the cheap path has to preserve
# ---------------------------------------------------------------------------
#
# Dropping the rebuild is only safe because clearing an occupant is already live
# on the current grid AND bumps TileGrid.structure_version, which drops the
# pathfinder's resolved-edge cache. If either stopped being true, a removed
# fence would keep blocking the cell it no longer stands on.


func test_clearing_an_occupant_reopens_the_cell_without_a_rebuild() -> void:
	var pf := Pathfinder.new()
	autofree(pf)
	pf._grid = TileGrid.new()
	for x in 3:
		pf._grid._test_put(Vector2i(x, 0),
				CellData.make_walkable(null, &"FLAT", Vector2i.ZERO, 0, 0))

	var blocker := Grids.Blocker.new()
	autofree(blocker)
	pf._grid.set_occupant(Vector2i(1, 0), blocker)
	assert_eq(pf.find_path(Vector2i(0, 0), Vector2i(2, 0)), [] as Array[Vector2i],
			"the blocked middle cell should sever the row")

	var version_before: int = pf._grid.structure_version
	pf._grid.clear_occupant(Vector2i(1, 0), blocker)
	assert_gt(pf._grid.structure_version, version_before,
			"clear_occupant must bump the version the edge cache validates against")

	# No rebuild() anywhere in this test — this is exactly what the controller
	# now does.
	pf.notify_graph_changed()
	assert_eq(pf.find_path(Vector2i(0, 0), Vector2i(2, 0)).size(), 3,
			"the cell is free again; the route must reopen without a rebuild")


# ---------------------------------------------------------------------------
# Standing structures: what an unrelated edit, and a rebuild, do to them
# ---------------------------------------------------------------------------

# Paints nothing: a fence only needs to be told its art landed.
class _BlankPlacer extends StructurePlacer:
	func _init() -> void:
		super._init(null)
	func paint(_cell: Vector2i, _kind: StringName, _altitude: int) -> bool:
		return true


func _ground_row(length: int) -> Pathfinder:
	var src := TileSetAtlasSource.new()
	src.texture = PlaceholderTexture2D.new()
	(src.texture as PlaceholderTexture2D).size = Vector2(32, 16)
	src.texture_region_size = Vector2i(32, 16)
	src.create_tile(Vector2i.ZERO)
	var ts := TileSet.new()
	ts.tile_size = Vector2i(32, 16)
	ts.add_custom_data_layer()
	ts.set_custom_data_layer_name(0, "tile_kind")
	ts.set_custom_data_layer_type(0, TYPE_STRING)
	ts.add_source(src, 0)
	src.get_tile_data(Vector2i.ZERO, 0).set_custom_data_by_layer_id(0, "FLAT")
	var layer := TileMapLayer.new()
	layer.tile_set = ts
	layer.set_meta("altitude", 0)
	for x in length:
		layer.set_cell(Vector2i(x, 0), 0, Vector2i.ZERO)
	add_child_autofree(layer)
	var pf := Pathfinder.new()
	pf.tile_map_layers = [layer] as Array[TileMapLayer]
	add_child_autofree(pf)
	return pf


func _fence_row(pf: Pathfinder, length: int) -> Array[Fence]:
	var out: Array[Fence] = []
	for x in length:
		var f := Fence.new()
		add_child_autofree(f)
		Fence.configure(f, Vector2i(x, 0), 0, _BlankPlacer.new(), pf)
		assert_true(f.build(), "precondition: fence %d stands" % x)
		out.append(f)
	return out


func test_an_edit_elsewhere_costs_a_standing_fence_nothing() -> void:
	var pf := _ground_row(4)
	_fence_row(pf, 4)
	var version: int = pf.grid().structure_version
	pf.notify_graph_changed()
	assert_eq(pf.grid().structure_version, version,
			"a re-claim per fence per signal drops the edge cache and makes a run O(n^2)")


func test_a_rebuild_keeps_every_fence_and_the_way_it_faces() -> void:
	var pf := _ground_row(4)
	var fences := _fence_row(pf, 4)
	for f in fences:
		assert_eq(f.kind(), TileSlots.FENCE_NW, "precondition: the row faces along itself")
	pf.rebuild()  # what building a bridge does
	for f in fences:
		assert_eq(pf.grid().occupant_at(f.cell), f, "fence %s still blocks its cell" % f.cell)
		assert_eq(f.kind(), TileSlots.FENCE_NW, "fence %s must not turn" % f.cell)


func test_a_rebuild_never_answers_from_the_grid_before_it() -> void:
	# A new grid counts its versions from the start, so it can land on the very number
	# the edge cache was filled at.
	var pf := _ground_row(3)
	var layer := pf.tile_map_layers[0]
	layer.erase_cell(Vector2i(1, 0))
	pf.rebuild()
	var gap_version: int = pf._grid.structure_version
	layer.set_cell(Vector2i(1, 0), 0, Vector2i.ZERO)
	pf.rebuild()
	pf._grid.structure_version = gap_version
	assert_eq(pf.find_path(Vector2i(0, 0), Vector2i(2, 0)).size(), 3)
	layer.erase_cell(Vector2i(1, 0))
	pf.rebuild()
	assert_eq(pf._grid.structure_version, gap_version, "precondition: the numbers collide")
	assert_eq(pf.find_path(Vector2i(0, 0), Vector2i(2, 0)).size(), 0)
