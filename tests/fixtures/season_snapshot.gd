extends RefCounted

## What a test may change on the run's clock and calendar, saved and put back.
## SeasonManager and TimeManager are autoloads, so a value a test leaves behind is
## the next file's starting point.
##
##   var _season := SeasonSnapshot.new()              # in before_each, before any write
##   _season.restore()                                # in after_each

const SEASON_PROPS: Array[StringName] = [
	&"phase", &"season_index", &"year", &"_day_at_season_start",
	&"days_per_year", &"season_count", &"season_cycle",
	&"starting_water", &"starting_tokens",
]
const TIME_PROPS: Array[StringName] = [
	&"paused", &"day_count", &"time_of_day", &"time_scale", &"seconds_per_game_day",
]

var _season: Dictionary[StringName, Variant] = {}
var _time: Dictionary[StringName, Variant] = {}


func _init() -> void:
	for prop in SEASON_PROPS:
		_season[prop] = SeasonManager.get(prop)
	# The array is held by reference; a test that appends would edit the snapshot.
	_season[&"season_cycle"] = SeasonManager.season_cycle.duplicate()
	for prop in TIME_PROPS:
		_time[prop] = TimeManager.get(prop)


func restore() -> void:
	for prop in _season:
		SeasonManager.set(prop, _season[prop])
	for prop in _time:
		TimeManager.set(prop, _time[prop])
