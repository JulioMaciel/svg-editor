class_name LayerLineRow
extends LineItem
## A Line's list row (.claude/docs/LINES.md) -- name + eye icon + right-click context menu (Delete,
## Close Path, Move to Layer), no child rows and none of LayerShapeRow's outline/tint/component/side-tag/
## drag-reorder machinery. Its identity and gestures are `LineItem`'s (shared with the grid's
## `LineTile`); this class owns only the list geometry.

const EYE_W := 16.0
const NAME_X := 24.0  # where the icon starts (the name follows it, see _name_x)
const ICON_SIZE := 18.0
const ICON_GAP := 6.0

var _indent := 0.0


func set_indent(v: float) -> void:
	_indent = v


func _eye_x() -> float:
	return size.x - TRASH_MARGIN - EYE_W


func _right_reserved_w() -> float:
	return EYE_W


func _name_x() -> float:
	return NAME_X + ICON_SIZE + ICON_GAP + _indent


## The Line's thumbnail icon, left of the name -- `LayerShapeRow.icon_rect`'s twin.
func icon_rect() -> Rect2:
	return Rect2(NAME_X + _indent, (size.y - ICON_SIZE) * 0.5, ICON_SIZE, ICON_SIZE)


func _draw_content(mid_y: float) -> void:
	look.draw_icon(self, icon_rect(), 1.0 if _visible_on else TileLook.HIDDEN_ALPHA)
	_draw_eye(Vector2(_eye_x() + EYE_W * 0.5, mid_y), 6.0, _visible_on)


func _eye_rect() -> Rect2:
	return Rect2(_eye_x(), 0.0, EYE_W, size.y)


func _pre_input(mb: InputEventMouseButton) -> bool:
	if mb.button_index == MOUSE_BUTTON_RIGHT:
		context_requested.emit(get_screen_position() + mb.position)
		return true
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return false
	if _eye_rect().has_point(mb.position):
		_eye_pressed(mb)
		return true
	return _modifier_click(mb)
