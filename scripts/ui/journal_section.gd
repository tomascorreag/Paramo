@tool
class_name JournalSection
extends Control

## One titled block of the journal's right page: a heading with its rule, and one
## row of content under it. This is the heading and the arithmetic that keeps the
## row off the page's warp seams; JournalResources and JournalKnownSet add the row.
##
## The heading is drawn, not a Label: page_warp.gdshader moves the page in
## `block_px` bands and the title face's 16-row line does not divide 18, so a Label
## fails tests/test_journal_pages.gd. See JournalTitle.

## Which spread of the book this section belongs to. FieldJournal.show_spread
## flips every section's visibility by this tag; "run" is the spread the book
## opens on.
@export var spread: StringName = &"run"

## Heading: a TRANSLATION KEY, resolved in _draw. Lowercase in every locale.
@export var title: String = "":
	set(value):
		title = value
		queue_redraw()

@export_group("Heading")
## Title face. Null falls back to the theme's Label font.
@export var header_font: Font = null:
	set(value):
		header_font = value
		_relayout()

## Must be a multiple of the face's native em (16 for FantasticBoogaloo).
@export var header_font_size: int = 16:
	set(value):
		header_font_size = value
		_relayout()

## Rows below the title's block that its rule sits at. Must stay clear of both
## seams of the block it lands in. Feeds the floor of `header_row_px`, so it can
## move the content row as well as the rule.
@export_range(0, 17) var header_underline_offset_px: int = 2:
	set(value):
		header_underline_offset_px = value
		_relayout()

## Whether the rule gets a block of its own or shares the content row's first one.
## SHARE_ROW is worth a whole block wherever the row's ink can clear the rule and
## still land clean; audit_page_blocks.gd prints whether it can. (It never does for
## the resources: an 18-row line box leaves no rows for a rule.)
@export var header_underline_mode: JournalTitle.Underline = JournalTitle.Underline.OWN_BLOCK:
	set(value):
		header_underline_mode = value
		_relayout()
		update_configuration_warnings()

## Air between the heading and the content row, in texels. Negative pulls the row
## up into the blank paper under the rule.
##
## A REQUEST, NOT THE ANSWER: `header_row_px()` snaps it to the nearest row top that
## keeps all of the row's ink off a seam it does not have to cross (JournalBlocks),
## never above the heading's own rule; ties go up, because a negative gap is a
## request to tighten. How much freedom that leaves is set by the art: a 30-texel
## fence in a 36-texel window can start at 7 of the 18 phases, a 21-texel ladder at
## 16, and an 18-row line box at one. The Inspector reports the correction;
## audit_page_blocks.gd prints every legal top.
@export_range(-36, 36) var header_gap_px: int = 0:
	set(value):
		header_gap_px = value
		_relayout()
		update_configuration_warnings()

## The page's warp quantisation: keep it equal to the page's `row_block_px`
## (tests/test_journal_pages.gd guards that). The heading rounds up to a whole
## number of these.
@export var block_px: int = 18:
	set(value):
		block_px = value
		_relayout()

@export var text_color: Color = Palette.P06:
	set(value):
		text_color = value
		queue_redraw()


## Wobble amplitude of the heading's rule. Named rather than left to
## JournalTitle.draw's default because `header_row_px`'s floor is computed from it:
## the rule inks `2 * this` rows more than its thickness, and a floor that misses
## them lets a tightened row print through the top of its own rule.
const _RULE_WOBBLE_PX: int = 1


# --- What a section adds ----------------------------------------------------

## Something the layout depends on changed. Fires during scene load too, before the
## node is in the tree.
func _relayout() -> void:
	queue_redraw()


## The content row's ink as JournalBlocks runs (offset from the row's top, height).
func content_ink_runs() -> Array[Vector2i]:
	return []


# What run `index` of content_ink_runs is called in a report.
func _content_name(index: int) -> String:
	return "row %d" % index


# --- Heading ----------------------------------------------------------------

## The title face actually used: the export if set, else the theme's Label font.
func active_header_font() -> Font:
	return header_font if header_font != null else get_theme_font(&"font", &"Label")


## Height of the title's own block(s), before any rule. Derived from the face, so a
## two-block title face cannot end up with its rule through its own descenders.
func title_block_px() -> int:
	return JournalTitle.row_px(active_header_font(), header_font_size, block_px, false)


## The row the rule is drawn at, in either underline mode: what the mode changes is
## whether the section charges itself a block for it.
func underline_y() -> int:
	return title_block_px() + header_underline_offset_px


## Where the content row starts: `requested_header_row_px`, snapped. Not cached —
## it reads the content's ink, which changes with half the exports, and the cost is
## arithmetic over a handful of entries.
func header_row_px() -> int:
	return JournalBlocks.snap_top(requested_header_row_px(), content_ink_runs(),
			block_px, JournalTitle.rule_floor(underline_y(), _RULE_WOBBLE_PX))


## The row top `header_gap_px` asked for, before the snap. The difference is what
## the block grid cost this section. The rule's floor is not applied here: reaching
## into its mostly blank block is a legitimate request, and the snap stops it short
## of the ink.
func requested_header_row_px() -> int:
	var underlined: bool = header_underline_mode == JournalTitle.Underline.OWN_BLOCK
	return JournalTitle.row_px(active_header_font(), header_font_size, block_px,
			underlined) + header_gap_px


## Every run of ink this section draws, in local space, labelled. What
## tests/test_journal_pages.gd and audit_page_blocks.gd check the warp contract on:
## the drawn pixels, not the nodes holding them.
func ink_runs() -> Array[Dictionary]:
	var heading := JournalTitle.ink_run(active_header_font(), header_font_size)
	var rule := JournalTitle.rule_ink(underline_y(), _RULE_WOBBLE_PX)
	var out: Array[Dictionary] = [
		{"name": "title", "top": heading.x, "height": heading.y},
		{"name": "rule", "top": rule.x, "height": rule.y},
	]
	var top: int = header_row_px()
	var runs := content_ink_runs()
	for i: int in runs.size():
		out.append({"name": _content_name(i), "top": top + runs[i].x, "height": runs[i].y})
	return out


func _get_configuration_warnings() -> PackedStringArray:
	var out := PackedStringArray()
	var resolved: int = header_row_px()
	var asked: int = requested_header_row_px()
	if resolved != asked:
		out.append(("header_gap_px %d puts the row under the heading at %d, which "
			+ "straddles a warp seam. Drawing at %d (gap %d). Run audit_page_blocks.gd "
			+ "for the legal tops.") % [header_gap_px, asked, resolved,
				resolved - (asked - header_gap_px)])
	for run: Dictionary in ink_runs():
		if not JournalBlocks.is_clean(run["top"], run["height"], block_px):
			out.append("%s inks %d rows at %d and crosses an avoidable seam"
				% [run["name"], run["height"], run["top"]])
	return out


func _draw() -> void:
	JournalTitle.draw(self, active_header_font(), header_font_size, title,
		int(size.x), text_color, underline_y(), _RULE_WOBBLE_PX)
