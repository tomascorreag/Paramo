class_name ShadowCull
extends RefCounted

## Culling rects for the teardrop ground shadows (shadow_oval.gdshader).
##
## Every shadow keeps its node at the altitude-0 position (that is its y-sort
## key) and the vertex shader moves the quad up by `visual_y_offset`, -8 px per
## half-step of altitude, and out sideways by up to |shadow_length| + cap_width.
## Godot culls a CanvasItem by the rect of its UNSHIFTED texture, so on high
## ground the engine discarded the shadow whenever that rect, `alt * 8` px below
## the drawn shadow, was off screen: at a18 the rect sits 144 px under the
## surface, off the bottom of a 270-px view whenever the shadow is in the upper
## half of the screen, and always at 8x. MEASURED in the cinematic renders:
## toggling every shadow on the a18 plateau changed 448 sampled pixels, 22,264
## with these rects.
##
## Coordinates are the item's local space, where the shader writes VERTEX.

## Widest a shadow quad gets: shadow_length's hint_range (64) plus the
## largest cap_width the plants scale to.
const HALF_WIDTH: float = 96.0
## Vertical reach of the quad around its offset (max_height <= 16, rounded up).
const HALF_HEIGHT: float = 32.0
## Deepest lift a walker can have: the tallest altitude layer (32 half-steps)
## plus headroom for a ladder climb's interpolation.
const MAX_WALKER_LIFT: float = 40.0 * Pathfinder.HALF_STEP_PX


## A shadow whose quad sits at `y_offset` (its final visual_y_offset).
static func cover_offset(item: CanvasItem, y_offset: float) -> void:
	cover_span(item, y_offset, y_offset)


## A shadow whose offset moves between `top` and `bottom` (top <= bottom).
static func cover_span(item: CanvasItem, top: float, bottom: float) -> void:
	if item == null:
		return
	RenderingServer.canvas_item_set_custom_rect(item.get_canvas_item(), true, Rect2(
			-HALF_WIDTH, top - HALF_HEIGHT,
			2.0 * HALF_WIDTH, bottom - top + 2.0 * HALF_HEIGHT))


## A walker's shadow, which can stand at any altitude on the map.
static func cover_walker(item: CanvasItem, base_offset: float) -> void:
	cover_span(item, base_offset - MAX_WALKER_LIFT, base_offset)
