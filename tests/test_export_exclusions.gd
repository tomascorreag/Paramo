extends GutTest

# Guards the web presets' exclude_filter. It drops scripts/tools/*, the test
# scenes, the TTFs and more from the pck, so anything the shipped game loads must
# live elsewhere. The filter is read from export_presets.cfg, never copied here.
# A miss does not show up on desktop or in this suite's other tests: the web
# build just fails to load the script. Two ways in are checked: the resource
# dependency graph from main.tscn, and path strings / tool class_names named
# in shipped code (load() by path and global classes are invisible to the graph).

const PRESETS := "res://export_presets.cfg"
const ROOT_SCENE := "res://scenes/main.tscn"
## The keys "Web Profile" may differ from "Web" in. Anything else and the profiler
## measures a build nobody ships.
const PROFILE_ONLY_KEYS: Array[String] = ["name", "custom_features", "export_path"]

var _presets := ConfigFile.new()
var _filters: PackedStringArray


func before_all() -> void:
	assert_eq(_presets.load(PRESETS), OK, "cannot read %s" % PRESETS)
	for section in _presets.get_sections():
		if _presets.get_value(section, "name", "") == "Web":
			for filter: String in String(_presets.get_value(section, "exclude_filter")).split(","):
				_filters.append(filter.strip_edges())


# The rule EditorExportPlatform._edit_files_with_filter applies: a glob against the
# path with and without res://, where * also crosses slashes.
func _is_excluded(path: String) -> bool:
	for filter in _filters:
		if path.matchn(filter) or path.trim_prefix("res://").matchn(filter):
			return true
	return false


func test_the_filter_is_read_and_matches_like_the_exporter() -> void:
	assert_gt(_filters.size(), 10, "the Web preset's exclude_filter was not found")
	assert_true(_is_excluded("res://scripts/tools/sim/sim_world.gd"))
	assert_true(_is_excluded("res://scripts/cinematics/cinematic_director.gd"))
	assert_false(_is_excluded("res://scripts/entities/player/player.gd"))
	assert_false(_is_excluded("res://assets/fonts/bitmap/tiny5_8.res"))


func test_the_profiling_preset_matches_the_shipping_one() -> void:
	var web := {}
	var profile := {}
	for section in _presets.get_sections():
		var is_options := section.ends_with(".options")
		var preset: String = _presets.get_value(section.trim_suffix(".options"), "name")
		if preset not in ["Web", "Web Profile"]:
			continue
		var into: Dictionary = web if preset == "Web" else profile
		for key in _presets.get_section_keys(section):
			if is_options or key not in PROFILE_ONLY_KEYS:
				into[key] = _presets.get_value(section, key)
	assert_gt(web.size(), 20, "read too little of the Web preset")
	assert_eq(profile, web)


# Phones are sent to docs/phone/ from the page head, and the deploy copies that
# folder by hand. Losing either half shows up only on a phone: a 404, or the game.
func test_a_touch_only_device_is_sent_to_the_phone_page() -> void:
	var redirected := 0
	for section in _presets.get_sections():
		var head: String = _presets.get_value(section, "html/head_include", "")
		if head.is_empty():
			continue
		redirected += 1
		var first := head.get_slice("</script>", 0)
		assert_string_contains(first, "location.replace('phone/')")
		assert_string_contains(first, "catch(e){}", "a browser that cannot answer must get the game")
	assert_eq(redirected, 2, "both web presets carry the redirect")

	var page := FileAccess.get_file_as_string("res://docs/phone/index.html")
	assert_string_contains(page, "href=\"../?play\"", "the way past the notice")
	for file in RegEx.create_from_string("(?:src=\"|poster=\"|url\\()([\\w.]+)").search_all(page):
		assert_true(FileAccess.file_exists("res://docs/phone/" + file.get_string(1)), file.get_string(1))
	assert_string_contains(
			FileAccess.get_file_as_string("res://.github/workflows/deploy.yml"), "cp docs/phone/*")


# ResourceLoader.get_dependencies entries look like "uid://…::Type::res://path"
# or "res://path::Type"; the res:// part is what the pck stores.
func _dep_path(entry: String) -> String:
	var at := entry.rfind("res://")
	if at < 0:
		return ""
	var path := entry.substr(at)
	var cut := path.find("::")
	return path if cut < 0 else path.substr(0, cut)


func test_main_scene_dependency_graph_avoids_excluded_files() -> void:
	var seen := {}
	var queue: Array[String] = [ROOT_SCENE]
	var offenders: Array[String] = []
	while not queue.is_empty():
		var path: String = queue.pop_back()
		if seen.has(path):
			continue
		seen[path] = true
		if _is_excluded(path):
			offenders.append(path)
		for entry in ResourceLoader.get_dependencies(path):
			var dep := _dep_path(entry)
			if dep != "" and not seen.has(dep):
				queue.append(dep)
	assert_gt(seen.size(), 50, "walked too little of the graph; is the root scene right?")
	assert_eq(offenders, [] as Array[String], "shipped scenes depend on files the web export drops")


func _shipped_scripts(dir: String, out: Array[String]) -> void:
	for file in DirAccess.get_files_at(dir):
		var path := dir.path_join(file)
		if file.ends_with(".gd") and not _is_excluded(path):
			out.append(path)
	for sub in DirAccess.get_directories_at(dir):
		if not sub.begins_with("."):
			_shipped_scripts(dir.path_join(sub), out)


func _code_without_comments(path: String) -> String:
	var lines := FileAccess.get_file_as_string(path).split("\n")
	for i in lines.size():
		var hash_at := lines[i].find("#")
		if hash_at >= 0:
			lines[i] = lines[i].substr(0, hash_at)
	return "\n".join(lines)


func test_shipped_code_names_no_excluded_path_or_tool_class() -> void:
	var tool_classes: Array[String] = []
	for entry in ProjectSettings.get_global_class_list():
		if _is_excluded(entry["path"]):
			tool_classes.append(entry["class"])
	assert_gt(tool_classes.size(), 0, "no excluded class_names; is the class cache built?")
	var scripts: Array[String] = []
	_shipped_scripts("res://", scripts)
	assert_gt(scripts.size(), 50, "found too few shipped scripts")

	var offenders: Array[String] = []
	var class_pattern := RegEx.create_from_string("\\b(" + "|".join(tool_classes) + ")\\b")
	# A directory literal counts too: "res://scripts/tools/" matches scripts/tools/*.
	var path_pattern := RegEx.create_from_string("\"(res://[^\"]+)\"")
	for path in scripts:
		var code := _code_without_comments(path)
		for literal in path_pattern.search_all(code):
			if _is_excluded(literal.get_string(1)):
				offenders.append("%s names %s" % [path, literal.get_string(1)])
		if code.contains(".ttf\""):
			offenders.append("%s loads a TTF" % path)
		var hit := class_pattern.search(code)
		if hit:
			offenders.append("%s uses tool class %s" % [path, hit.get_string()])
	assert_eq(offenders, [] as Array[String], "shipped code reaches into files the web export drops")
