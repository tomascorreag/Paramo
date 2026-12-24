class_name JournalPageControl
extends Control

## A control that sits over the book's outer page edges and takes the reader
## somewhere else: the bent corners (JournalPageCorners) and the fore-edge tab
## (JournalForeEdge). Both live under Book/BookArt, draw over the paper, and are hit
## only where they show, so the rest of their rect falls through to the page.
##
## The pointer is watched from `_input`, not `_gui_input`: a node that is only hit
## inside its own marks would never hear the pointer approaching one.

## The pages' outer edges and rows, in BookArt space (field_journal.tscn:
## PageLeft x 60..217, PageRight x 264..420, both y 21..252).
const PAGE_LEFT_EDGE_X: int = 60
const PAGE_RIGHT_EDGE_X: int = 420
const PAGE_TOP_Y: int = 21
const PAGE_BOTTOM_Y: int = 252

## How far INTO the paper from its outer edge these controls answer. One number for
## both, so beside the tab the whole strip is the tab's and none of it a corner's.
const REACH_PX: int = 20


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_filter = Control.MOUSE_FILTER_STOP
	var j := journal()
	if j != null:
		# Where there is to go changes with the page: re-read the pointer, so a mark
		# that just lost its page drops without the mouse moving.
		j.spread_changed.connect(func(_s: StringName) -> void: _rehover())
		j.browsable_changed.connect(_rehover)
		j.closed.connect(func() -> void: hover(Vector2(-1000, -1000)))


## The journal this control turns.
func journal() -> FieldJournal:
	return FieldJournal.of(self)


## Pointer at `_local` (this node's space): show what it is near. Public so tests
## and the preview tools set the hover without synthesising events.
func hover(_local: Vector2) -> void:
	pass


## The click path, public for the same reason. False when nothing there answers.
func handle_click(_local: Vector2) -> bool:
	return false


func _rehover() -> void:
	# Nothing on the page answers from under the album.
	var j := journal()
	var covered: bool = j != null and j.album != null and j.album.is_open()
	hover(Vector2(-1000, -1000) if covered else get_local_mouse_position())


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and is_visible_in_tree():
		_rehover()


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT \
			and handle_click(mb.position):
		accept_event()
