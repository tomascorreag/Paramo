extends GutTest

# Building clears whatever plant is on the cell; planting clears ground cover only,
# and nothing clears a rock or another structure.

const CELL := Vector2i(2, 2)
const PLAYER := Vector2i(1, 2)
const PLANT_SCENE: PackedScene = preload("res://scenes/objects/frailejon.tscn")
const BOUGHT: PlantObjectData = preload("res://resources/objects/frailejon.tres")
const GROUND_COVER: PlantObjectData = preload("res://resources/objects/calamagrostis.tres")

var pf: Pathfinder
var host: Node2D
var controller: TileInteractionController


func before_each() -> void:
	pf = Pathfinder.new()
	pf._grid = TileGrid.new()  # no layers here, so rebuild() never makes one
	add_child_autofree(pf)
	for x in 5:
		for y in 5:
			pf._grid._test_put(Vector2i(x, y),
					CellData.make_walkable(null, &"FLAT", Vector2i.ZERO, 0, 0))
	host = Node2D.new()
	add_child_autofree(host)
	controller = TileInteractionController.new()
	controller.pathfinder = pf
	controller.world = host
	add_child_autofree(controller)


func _plant(data: PlantObjectData) -> Frailejon:
	var plant := PLANT_SCENE.instantiate() as Frailejon
	plant.cell = CELL
	plant.data = data
	host.add_child(plant)
	return plant


func _offers(id: StringName) -> bool:
	var ctx := ActionContext.new()
	ctx.cell = CELL
	ctx.player_cell = PLAYER
	ctx.pathfinder = pf
	ctx.tile = pf.grid().get_tile(CELL)
	ctx.tile_interaction = controller
	ctx.traversal = autofree(TraversalPlacementController.new())
	for action: TileAction in TileInteractionController._all_actions():
		if action.id == id:
			return action.is_available(ctx)
	fail_test("no action %s" % id)
	return false


func test_every_build_verb_is_offered_on_every_plant() -> void:
	for data: PlantObjectData in [BOUGHT, GROUND_COVER]:
		var plant := _plant(data)
		assert_eq(pf.grid().occupant_at(CELL), plant)
		for id: StringName in [&"build_fence", &"build_bridge", &"build_ladder", &"build_camera_trap"]:
			assert_true(_offers(id), "%s on %s" % [id, data.id])
		assert_true(PlacementSite.new(pf, PLAYER).blocked.is_empty(), "nor in the way of a run")
		plant.free()


func test_planting_only_replaces_ground_cover() -> void:
	var plant := _plant(BOUGHT)
	assert_false(_offers(&"plant_hypericum"))
	plant.free()
	plant = _plant(GROUND_COVER)
	assert_true(_offers(&"plant_hypericum"))
	plant.free()


func test_a_camera_trap_takes_the_plants_place() -> void:
	var plant := _plant(BOUGHT)
	controller.place_camera_trap(CELL)
	assert_true(pf.grid().occupant_at(CELL) is CameraTrap)
	assert_true(plant.is_queued_for_deletion())
	assert_false(_offers(&"build_fence"), "and a camera trap is not cleared")
	assert_true(PlacementSite.new(pf, PLAYER).blocked.has(CELL))
