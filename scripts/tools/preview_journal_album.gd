extends SceneTree

# ============================================================================
# preview_journal_album.gd — an animal's page and the polaroids it deals
# ============================================================================
#
# Opens the journal on the conejo with 1, 5 and 45 annotated pictures (and with 5 on the
# right page), points at the page's polaroid, clicks it, points at one of the hand, looks at
# it large and puts everything back. Real mouse events, at 1080p. Writes to --out (default
# preview_out/journal_album) <case>_page / _hover / _deal0..3 / _dealt / _point / _large /
# _gather / _back.
#
# What to look for: _deal0 must lie on _hover without a jump, and _back must be _page.
# Exits 1 when a click does not do its job, or when _back is not _page.
#
# --locale es_CO for the other language. No --headless.
#
# ============================================================================

## Name, pictures, and whether a plant takes the left page.
const CASES: Array = [["one", 1, false], ["few", 5, false], ["many", 45, false], ["right", 5, true]]

var _out := "res://preview_out/journal_album/"
var _journal: Node
var _codex: Node
var _failed: bool = false


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("preview_journal_album needs a rendering context. Drop --headless.")
		quit(1)
		return
	_out = ToolArgs.out_dir(_out)
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	_run.call_deferred()


func _run() -> void:
	await process_frame
	root.get_node(^"/root/LocaleManager").call(&"set_locale", ToolArgs.value("--locale", "en_GB"))
	var conejo: Resource = load("res://resources/fauna/conejo.tres")
	for case: Array in CASES:
		_codex = (load("res://scripts/systems/ecology/species_codex.gd") as GDScript).new()
		root.add_child(_codex)
		_journal = (load("res://scenes/ui/field_journal.tscn") as PackedScene).instantiate()
		root.add_child(_journal)
		await _wait(0.1)
		if case[2]:
			_codex.discover(&"frailejon")
		for i: int in case[1]:
			_codex.keep_picture(&"conejo", {
				"species": conejo, "photo": conejo.trap_photos[i % conejo.trap_photos.size()],
				"day": 1 + i / 2, "time": fmod(0.07 + 0.31 * i, 1.0), "found": true,
			})
		_codex.discover(&"conejo")
		_journal.present(&"conejo")
		await _wait(0.5)
		await _look_through(case[0])
		_journal.free()
		_codex.free()
	quit(1 if _failed else 0)


func _look_through(name: String) -> void:
	var held: Control
	for plate: Node in _journal._plates():
		if plate._held != null and plate._held.is_visible_in_tree():
			held = plate._held
	if held == null:
		_check(false, "%s: the page has no polaroid of the player's" % name)
		return
	var album: Control = _journal.album
	var page := _shot(name + "_page")
	_mouse(held, Vector2(0.5, 0.5), false)
	await _wait(0.3)
	_check(held._up > 0.99, "%s: the polaroid did not answer to the mouse" % name)
	_shot(name + "_hover")
	_mouse(held, Vector2(0.5, 0.5), true)
	await process_frame
	_shot(name + "_deal0")
	_check(album.is_open(), "%s: a click did not open the album" % name)
	for i in 3:
		await _wait(0.1)
		_shot(name + "_deal%d" % (i + 1))
	await _wait(0.4)
	var hand: Control = album._hand
	var many: bool = hand.count() > 1
	if many:
		_shot(name + "_dealt")
		var i: int = hand.count() / 3
		var at: Vector2 = Vector2(hand.rest_at(i), hand.place(i).y) / hand.size
		_mouse(hand, at, false)
		await _wait(0.5)
		_check(hand.spread and hand.focus == i, "%s: the hand did not open" % name)
		_shot(name + "_point")
		_mouse(hand, at, true)
		await _wait(0.4)
	_check(album.is_enlarged(), "%s: the whole picture did not show" % name)
	_shot(name + "_large")
	_mouse(album._big, Vector2(0.06, 0.1), true)
	await _wait(0.5)
	if many:
		_check(album.is_open() and not album.is_enlarged(), "%s: it did not go back to the hand" % name)
		_mouse(hand, Vector2(0.5, 0.97), true)
		await _wait(0.14)
		_shot(name + "_gather")
		await _wait(0.4)
	_check(not album.is_open() and _journal.is_open(), "%s: they did not go back to the page" % name)
	_mouse(hand, Vector2(0.5, 0.97), false)
	await _wait(0.3)
	var metrics: Dictionary = page.compute_image_metrics(_shot(name + "_back"), false)
	_check(metrics["max"] == 0.0, "%s: the page is not as it was (off by %s)" % [name, metrics["max"]])


# The mouse moved to `uv` of `on`, and clicked there or not.
func _mouse(on: Control, uv: Vector2, click: bool) -> void:
	var at: Vector2 = root.get_final_transform() * on.get_global_transform_with_canvas() * (uv * on.size)
	var move := InputEventMouseMotion.new()
	move.position = at
	move.global_position = at
	root.push_input(move)
	for pressed: bool in ([true, false] if click else []):
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = at
		e.global_position = at
		root.push_input(e)


func _shot(name: String) -> Image:
	var img := root.get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path("%s%s.png" % [_out, name]))
	return img


func _check(ok: bool, what: String) -> void:
	if not ok:
		push_error("preview_journal_album: %s." % what)
		_failed = true


func _wait(seconds: float) -> void:
	await create_timer(seconds, true).timeout
