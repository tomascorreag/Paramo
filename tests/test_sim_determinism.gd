extends GutTest

# The balance simulator's foundational property: a run is a pure function of
# (run_seed, scenario). Runs the REAL stack — SimWorld terrain + paint, the
# Pathfinder, FireManager, weather model, economy — twice at the same seed
# through SimRunner (the same code path the CLI uses) and requires identical
# run rows. Uses the short_run scenario shape (4-day year, 1 day/season) so
# the full-run loop, season rollovers and planning pass-through are all
# exercised without the full 24-day cost.

const SeasonSnapshot = preload("res://tests/fixtures/season_snapshot.gd")

var _world: SimWorld = null
var _runner: SimRunner = null
var _season: SeasonSnapshot


func before_each() -> void:
	_season = SeasonSnapshot.new()

	# Pin the season shape: the 4-day expectation depends on 4 seasons of
	# (days_per_year 4) / (cycle size 4) = 1 day each, whatever the game ships.
	var dry: SeasonProfile = load("res://resources/seasons/dry.tres")
	var wet: SeasonProfile = load("res://resources/seasons/wet.tres")
	SeasonManager.season_cycle = [dry, wet, dry, wet] as Array[SeasonProfile]
	SeasonManager.season_count = 4

	_world = SimWorld.new()
	add_child_autofree(_world)
	_runner = SimRunner.new()
	_runner.world = _world
	add_child_autofree(_runner)


func after_each() -> void:
	# The runner leaves the autoloads at RUN_OVER; put everything back so the
	# rest of the suite sees the state it expects, and detach FireManager from
	# the about-to-be-freed sim world so its _process can't touch stale layers.
	FireManager.detach_world()
	FireManager.spawn_vfx = true
	_season.restore()
	ResourceLedger.reset()


func test_same_seed_same_scenario_identical_run_rows() -> void:
	# Both maps: level1 is the one that matters, legacy is the one that burns.
	for map in SimScenarios.MAPS:
		var scenario: Dictionary = {
			"name": "determinism_fixture",
			"map": map,
			"balance": {"SeasonManager": {"days_per_year": 4}},
		}
		var a: Dictionary = _runner.run_one(4242, scenario, true)
		var b: Dictionary = _runner.run_one(4242, scenario, true)

		assert_eq(a["run"], b["run"],
				"%s: same (seed, scenario) must produce a byte-identical run row" % map)
		assert_eq(a["days"], b["days"], "%s: and identical per-day rows" % map)
		assert_eq(int(a["run"]["days"]), 4, "%s: the 4-day fixture ran to completion" % map)


func test_a_run_is_on_the_mountain_the_game_ships() -> void:
	# The sim ran on default terrain params until 2026-12-22 and nothing noticed.
	_runner.run_one(7, {"balance": {"SeasonManager": {"days_per_year": 4}}})
	var shipped := TerrainGenerator.generate(ShippingMap.params(7))
	var wrong: int = 0
	for y in shipped.height:
		for x in shipped.width:
			if _world.grid.at(x, y).altitude != shipped.at(x, y).altitude:
				wrong += 1
	assert_eq(wrong, 0, "cells at another altitude than level1's")
	assert_eq(_world.grid.ecosystem, ShippingMap.ecosystem())


func test_run_outcome_is_independent_of_position_in_process() -> void:
	# The stronger property back-to-back reruns can't check: a seed's outcome
	# must not depend on WHAT RAN BEFORE it on the shared autoloads/world.
	# Caught in the wild twice — TimeManager._current_period surviving
	# start_run (an extra weather roll for the first run only) and last run's
	# rocks re-claiming cells on the next run's fresh grid. Both made
	# --seed0-sharded sweeps disagree with single-process sweeps.
	var scenario: Dictionary = {
		"name": "determinism_fixture",
		"balance": {"SeasonManager": {"days_per_year": 4}},
	}
	var a: Dictionary = _runner.run_one(7777, scenario, false)
	_runner.run_one(1, scenario, false)
	_runner.run_one(2, scenario, false)
	var b: Dictionary = _runner.run_one(7777, scenario, false)
	assert_eq(a["run"], b["run"],
			"seed 7777 must produce the same row regardless of prior runs")


func test_different_seeds_diverge() -> void:
	# Not a strict requirement per-pair (two seeds can coincide by chance on a
	# single metric), so compare the whole row — collision odds across every
	# float column are negligible.
	var scenario: Dictionary = {
		"name": "determinism_fixture",
		"balance": {"SeasonManager": {"days_per_year": 4}},
	}
	var a: Dictionary = _runner.run_one(1, scenario, false)
	var b: Dictionary = _runner.run_one(2, scenario, false)
	assert_ne(a["run"], b["run"], "different seeds should produce different runs")


func test_a_fire_override_lasts_one_run() -> void:
	# Two knobs on one resource: the run gets a copy, and the shipped profile comes back.
	var shipped: FireProfile = FireManager.profile
	var fires: Dictionary = {}
	for rate: float in [0.0, 0.05]:
		var row: Dictionary = _runner.run_one(4242, {
			"name": "fire_override",
			"map": SimScenarios.MAP_LEGACY,
			"balance": {
				"SeasonManager": {"days_per_year": 4},
				"FireManager": {"profile:ignition_rate_per_sample": rate,
						"profile:first_ignition_day": 0},
			},
		})
		fires[rate] = int(row["run"]["fires_ignited"])
		assert_same(FireManager.profile, shipped)
	assert_eq(fires[0.0], 0, "no ignition rate, no fires")
	assert_gt(fires[0.05], 0)
	assert_eq(shipped.first_ignition_day, 1, "the shared resource was never written to")
