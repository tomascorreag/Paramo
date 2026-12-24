@tool
extends SceneTree

# ============================================================================
# generate_terrain_cli.gd — CLI bake tool
# ============================================================================
#
# Loads an inherited procedural map scene, runs the generator + painter, and
# saves the scene back with painted tiles baked in. Use for reproducible
# build outputs or to capture a "favorite seed" snapshot.
#
# Usage:
#   godot --headless --path . --script res://scripts/tools/generate_terrain_cli.gd \
#         -- <scene_path> [seed]
#
# Example:
#   godot --headless --path . --script res://scripts/tools/generate_terrain_cli.gd \
#         -- res://scenes/maps/procedural_test.tscn 12345
#
# Top altitude (and every other generation knob) lives on the
# `TerrainGenerationParams` Resource referenced by the scene's
# ProceduralWorld node. To change it without touching code, edit the
# referenced `.tres` directly under `res://resources/terrain/`.
#
# ============================================================================


const DRAFT := "user://terrain_bake_draft.tscn"


func _init() -> void:
	# After the first frame: until then the autoloads have no names, every script that
	# uses one fails to compile, and the scene would be saved without them.
	_bake.call_deferred()


func _bake() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		_print_usage()
		quit(1)
		return

	var scene_path: String = args[0]
	var packed: PackedScene = load(scene_path) as PackedScene
	if packed == null:
		push_error("generate_terrain_cli: failed to load scene '%s'." % scene_path)
		quit(1)
		return

	var root: Node = packed.instantiate(PackedScene.GEN_EDIT_STATE_MAIN)
	if root == null:
		push_error("generate_terrain_cli: instantiate failed for '%s'." % scene_path)
		quit(1)
		return

	var pw: Node = _find_procedural_world(root)
	if pw == null:
		push_error("generate_terrain_cli: no ProceduralWorld node found in scene.")
		quit(1)
		return

	if args.size() > 1:
		pw.seed_override = int(args[1])

	# Force-call generation. ProceduralWorld.regenerate is editor-safe.
	pw.regenerate()

	var pack_result := PackedScene.new()
	var pack_err := pack_result.pack(root)
	if pack_err != OK:
		push_error("generate_terrain_cli: pack failed (%s)." % pack_err)
		quit(1)
		return

	# Written beside first, so a scene that lost a script never replaces the real one.
	var draft_err := ResourceSaver.save(pack_result, DRAFT)
	if draft_err != OK or FileAccess.get_file_as_string(DRAFT).contains("\nscript = null"):
		push_error("generate_terrain_cli: a script in '%s' did not load; nothing saved." % scene_path)
		quit(1)
		return

	var uid: int = ResourceLoader.get_resource_uid(scene_path)
	var save_err := ResourceSaver.save(pack_result, scene_path)
	if save_err == OK and uid != ResourceUID.INVALID_ID:
		save_err = ResourceSaver.set_uid(scene_path, uid)
	if save_err != OK:
		push_error("generate_terrain_cli: ResourceSaver.save failed (%s)." % save_err)
		quit(1)
		return

	var effective_seed: int = pw.seed_override
	if effective_seed < 0 and pw.generation_params != null:
		effective_seed = pw.generation_params.seed
	print("generate_terrain_cli: baked '%s' (seed=%d)." % [scene_path, effective_seed])
	quit(0)


# By script and not by class: ProceduralWorld names an autoload, so naming it here would
# compile it too early.
func _find_procedural_world(node: Node) -> Node:
	var script := node.get_script() as Script
	if script != null and script.get_global_name() == &"ProceduralWorld":
		return node
	for child in node.get_children():
		var found := _find_procedural_world(child)
		if found != null:
			return found
	return null


func _print_usage() -> void:
	print("Usage: --script res://scripts/tools/generate_terrain_cli.gd -- <scene_path> [seed]")
