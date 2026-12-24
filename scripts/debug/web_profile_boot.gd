extends Node2D

## Sits on scenes/main.tscn and does NOTHING unless asked. Its only job is to
## give scripts/debug/profile_web.gd a way in on a platform that has no command
## line: the web export boots `run/main_scene` and that is the whole interface.
##
##   web:      http://localhost:8000/?profile           (&fires=80&visitors=12)
##   desktop:  --path . --scene res://scenes/main.tscn -- --profile
##
## The harness attaches to the LIVE game rather than replacing the scene, so what
## it measures is the shipped build with the shipped map, not a synthetic rig.
##
## This is the one game-facing file the profiler touches. Keep it inert: an
## unflagged boot must not load the shader, the script, or anything else — a
## measurement tool that costs the player a frame has defeated itself.
##
## WEB BUILDS NEED THE "profiling" FEATURE (added 2026-08-17). On web the flags
## come from the URL, which on the deployed build is PUBLIC input — anyone could
## open the live site at ?profile and spin up the harness in their own tab. The
## "Web Profile" export preset carries custom_features="profiling"; the shipped
## "Web" preset does not, so there `?profile` reads as an ordinary boot.
##
## Gating on OS.is_debug_build() instead would have been wrong: the whole point of
## this harness is that it measures a RELEASE build (see dev-notes/performance.md),
## and a debug export's frame cost says nothing about the shipped one.
##
## Desktop is deliberately NOT gated. Its flags come from the command line, which
## is not a public surface — anyone who can pass `-- --profile` can already run
## any script in the project. Custom features are a property of an export preset,
## and there is no desktop preset to hang one on.
##
## Export with:  mkdir -p build/web-profile
##               godot --path . --headless --export-release "Web Profile"
## (Godot will not create the target folder itself.)

const PROFILER := "res://scripts/debug/profile_web.gd"
## `profile=rain`: the frame it starts to rain on, instead of the whole frame's makeup.
const RAIN_ONSET_PROFILER := "res://scripts/debug/profile_rain_onset.gd"


## The seed goes in on the way DOWN the tree, before ProceduralWorld._ready reads
## it, so the pinned map is the only one ever generated.
func _enter_tree() -> void:
	var q: Dictionary = _flags()
	# Before RainLayer._ready, which is where the warm-up starts.
	if q.has("nowarm"):
		Engine.set_meta(RainLayer.SKIP_WARM_UP, true)
	if not q.has("seed"):
		return
	var pw := find_child("ProceduralWorld", true, false)
	if pw == null:
		push_error("web_profile_boot: no ProceduralWorld, seed not applied.")
		return
	pw.set(&"randomize_seed_on_ready", false)
	pw.set(&"seed_override", int(q["seed"]))


func _ready() -> void:
	var q: Dictionary = _flags()
	if q.is_empty():
		return
	if q["profile"] == "rain":
		var onset: Node = load(RAIN_ONSET_PROFILER).new()
		onset.set(&"cold", q.has("cold"))
		get_tree().root.add_child.call_deferred(onset)
		return
	var probe: Node = load(PROFILER).new()
	if q.has("fires"):
		probe.set(&"fires", int(q["fires"]))
	if q.has("visitors"):
		probe.set(&"visitors", int(q["visitors"]))
	# `seed` pins the map. level1 ships randomize_seed_on_ready = true, so two
	# runs generate two DIFFERENT mountains — measured at 2937 / 2939 / 3025
	# ground tiles across three runs, which is more variation than most of the
	# effects being measured. Any A/B that spans two runs is meaningless without
	# this.
	if q.has("seed"):
		probe.set(&"map_seed", int(q["seed"]))
	# `ysort=0` paints the ground layers with Y-sort DISABLED. It has to be a
	# boot flag rather than a block toggle because flipping y_sort_enabled after
	# the tiles are painted may not rebuild the layer's CanvasItems at all —
	# which is exactly why the in-run probe's answer could not be trusted.
	# Here is still before the paint: regenerate_async waits a frame first.
	if q.has("ysort") and int(q["ysort"]) == 0:
		probe.set(&"ground_ysort", false)
		for l: Node in find_children("Ground*", "TileMapLayer", true, false):
			(l as TileMapLayer).y_sort_enabled = false
	# Deferred: _ready runs while the map is still building its own tree, and the
	# harness starts by walking that tree.
	get_tree().root.add_child.call_deferred(probe)


## The flags, or nothing if this launch is not a profiling one.
func _flags() -> Dictionary:
	if OS.has_feature("web") and not OS.has_feature("profiling"):
		return {}
	var q: Dictionary = _query()
	return q if q.has("profile") else {}


## Flags from the URL on web, from the command line elsewhere, normalised to one
## dictionary so the harness has a single entry point on both. `?profile` and
## `?profile=1` both count — a bare key is the natural way to write it.
func _query() -> Dictionary:
	var out: Dictionary = {}
	var raw: String = ""
	if OS.has_feature("web"):
		raw = String(JavaScriptBridge.eval("location.search.slice(1)", true))
	else:
		var argv := OS.get_cmdline_user_args()
		var parts: PackedStringArray = []
		for a in argv:
			if a.begins_with("--"):
				parts.append(a.substr(2))
		raw = "&".join(parts)
	for pair in raw.split("&", false):
		var kv: PackedStringArray = pair.split("=", true, 1)
		out[kv[0]] = kv[1] if kv.size() > 1 else "1"
	return out
