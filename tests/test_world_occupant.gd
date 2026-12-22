extends GutTest

# WorldOccupant's claim on the grid, which every plant, rock, camera and
# structure shares, and what TileGrid lets be placed on top of it.

const CELL := Vector2i(1, 0)

var pf: Pathfinder


class _Post extends WorldOccupant:
	var yields := false
	var yields_to_building := false
	func occupant_kind() -> StringName:
		return &"post"
	func occupied_cells() -> Array[Vector2i]:
		return [CELL]
	func is_displaceable(by_building: bool = false) -> bool:
		return yields or (by_building and yields_to_building)


class _Hut extends _Post:
	func is_built() -> bool:
		return true


func before_each() -> void:
	pf = Pathfinder.new()
	pf._grid = TileGrid.new()  # no layers here, so rebuild() never makes one
	add_child_autofree(pf)
	for x in 3:
		_ground(Vector2i(x, 0))


func _ground(cell: Vector2i) -> void:
	pf._grid._test_put(cell, CellData.make_walkable(null, &"FLAT", Vector2i.ZERO, 0, 0))


func _post(yields := false) -> _Post:
	var post := _Post.new()
	post.yields = yields
	add_child(post)
	post.claim_cells()
	return post


# What Pathfinder.rebuild does: a fresh grid, then the signal.
func _new_grid() -> void:
	pf._grid.clear_occupant(CELL)
	pf.grid_rebuilt.emit()


func test_the_claim_is_renewed_on_a_new_grid() -> void:
	var post := _post()
	_new_grid()
	assert_eq(pf.grid().occupant_at(CELL), post)
	post.free()


func test_a_standing_claim_costs_the_edge_cache_nothing() -> void:
	var post := _post()
	var version: int = pf.grid().structure_version
	post.claim_cells()
	assert_eq(pf.grid().structure_version, version)
	post.free()


func test_leaving_the_tree_releases_it() -> void:
	_post().free()
	assert_null(pf.grid().occupant_at(CELL))
	_new_grid()
	assert_null(pf.grid().occupant_at(CELL), "and nothing is left listening")


func test_a_dying_node_does_not_claim_again() -> void:
	var post := _post()
	post.queue_free()
	_new_grid()
	assert_null(pf.grid().occupant_at(CELL))


func test_a_released_node_does_not_claim_again() -> void:
	var post := _post()
	post.release_cells()
	_new_grid()
	assert_null(pf.grid().occupant_at(CELL))
	post.free()


func test_held_cells_leaves_out_ground_cover() -> void:
	var post := _post()
	assert_eq(pf.grid().held_cells(), {CELL: true})
	assert_false(TileGrid.gives_way(post))
	post.yields = true
	assert_true(pf.grid().held_cells().is_empty())
	assert_true(TileGrid.gives_way(post))
	assert_true(TileGrid.gives_way(null), "bare ground")
	post.free()


func test_building_clears_a_plant_that_planting_does_not() -> void:
	var plant := _post()
	plant.yields_to_building = true
	assert_false(TileGrid.gives_way(plant))
	assert_true(TileGrid.gives_way(plant, true))
	assert_true(pf.grid().held_cells().is_empty(), "the building rule")
	var hut := _Hut.new()
	add_child_autofree(hut)
	hut.claim_cells()
	assert_eq(pf.grid().occupant_at(CELL), hut)
	assert_true(plant.is_queued_for_deletion())
	_new_grid()
	assert_eq(pf.grid().occupant_at(CELL), hut, "the cleared plant does not come back")


# --- Shadow taper -----------------------------------------------------------

func test_the_shadow_stops_at_the_first_cell_at_another_altitude() -> void:
	assert_eq(ShadowTaper.cutoff(Vector3(1, 0, 0)), 16.0)
	assert_eq(ShadowTaper.cutoff(Vector3(0, -1, 5)), 48.0)
	assert_eq(ShadowTaper.cutoff(Vector3(0, 0.2, 99)), 80.0)
	assert_eq(ShadowTaper.cutoff(Vector3.ZERO, 27.0), 27.0)
