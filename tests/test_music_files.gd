extends GutTest

## The web build downloads the music ahead of the first click from the "// files:" line of the
## song's published copy (scripts/tools/sync_music.gd writes it, docs/music/paramo-music.js
## reads it). A file missing from it comes late, and its first notes are dropped.

const Sync: GDScript = preload("res://scripts/tools/sync_music.gd")


func _files_of(song: String, unknown: Array[String] = []) -> PackedStringArray:
	return Sync.files_of(song, unknown)


func test_the_published_song_is_its_source_with_the_files_it_plays() -> void:
	for song: String in Sync.PUBLISHED:
		var source := FileAccess.get_file_as_string(Sync.SRC_DIR + song)
		var copy := FileAccess.get_file_as_string(Sync.DST_DIR + song)
		assert_true(copy.ends_with(source), "%s: run sync_music.gd" % song)
		var unknown: Array[String] = []
		var files := _files_of(source, unknown)
		assert_eq(unknown, [] as Array[String], song)
		assert_string_contains(copy, "\n// files: %s\n" % " ".join(files))
		for file: String in files:
			assert_true(FileAccess.file_exists(Sync.DST_DIR + file), file)


func test_a_sound_is_the_file_the_engine_would_ask_for() -> void:
	assert_eq(_files_of("""
		x.sound("gm_pan_flute").n(1).gain(1)  // .sound("gm_recorder").n(3)
		sound(`cr@8 ~ bd:3
			sh*2 cr`)"""), PackedStringArray(["samples/uzu-drumkit.json",
			"soundfonts/0750_FluidR3_GM_sf2_file.js",
			"samples/uzu-drumkit/cr/10_cr_switchangel.flac",
			"samples/uzu-drumkit/bd/13_bd_mot4i.flac",
			"samples/uzu-drumkit/sh/10_sh_switchangel.wav"]))


func test_a_sound_that_is_not_here_is_reported() -> void:
	var unknown: Array[String] = []
	# The flute without its .n() is JCLive, which is not vendored (soundfonts/README.md).
	_files_of("""sound("gm_pan_flute"), sound("cowbell"), s("bd"), sound("bd").bank("x")""", unknown)
	assert_eq(unknown, ["s()", "bank()", "gm_pan_flute:0", "cowbell:0"] as Array[String])


func test_the_page_script_loads_the_engine_the_list_was_read_from() -> void:
	var page := FileAccess.get_file_as_string(Sync.DST_DIR + "paramo-music.js")
	assert_string_contains(page, String(Sync.ENGINE).trim_prefix(Sync.DST_DIR))
