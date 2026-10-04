class_name LayersLeaf
extends PanelRow
## A leaf row of the Layers dock -- a shape (`ShapeItem`: list row or grid tile) or a Line
## (`LayersPanel._LineRow`). They share one gesture set, held here once: a plain press selects,
## ctrl / shift / alt toggle, range-select and sibling-select, the eye toggles visibility (Ctrl+click on
## it solos), a right click asks for the row's menu. A subclass says where its eye sits and what a press
## logs. Leaves are not trash-deletable: Delete lives in the context menu (the eye owns the rightmost slot).

signal pressed
signal toggled_visible(on: bool)
## Ctrl+click on the eye -- keep this row (and the multi-select it sits in) visible, hide everything
## else. Flips nothing locally: the shell's refresh redraws every eye, see LayersPanel._on_leaf_eye_solo.
signal solo_requested
signal context_requested(screen_pos: Vector2)
signal multi_toggle_requested
## Shift-click -- see _Row.range_select_requested, the same gesture on a layer row.
signal range_select_requested
## Alt-click -- select every sibling of the same kind directly under this row's own layer, see
## LayersPanel._on_shape_alt_select / _on_line_alt_select.
signal alt_select_requested
## The mouse entered / left this row -- canvas hover preview, the hover card.
signal hover_entered
signal hover_exited

var layer_id := -1
var _visible_on := true
var _preview_alpha := 1.0  # app-only, see LayersPanel._shape_preview_alpha


## See LayersPanel.set_shape_preview_alpha's doc -- app-only, purely a draw-time dim (of the eye, and
## on a grid tile of its art), not a model mutation.
func set_preview_alpha(v: float) -> void:
	_preview_alpha = v
	queue_redraw()


func _show_trash() -> bool:
	return false


func _trash_reserved_w() -> float:
	return 0.0  # no trash column: the eye sits at TRASH_MARGIN, so the name runs right up to it


func _on_mouse_entered() -> void:
	super()
	hover_entered.emit()


func _on_mouse_exited() -> void:
	super()
	hover_exited.emit()


func _draw_eye(c: Vector2, r: float, on: bool) -> void:
	PanelRow.draw_eye_glyph(self, c, r, on, _preview_alpha)


## Where the eye sits -- the subclass's geometry.
func _eye_rect() -> Rect2:
	return Rect2()


## The eye's hover hint -- a Line's has no preview alpha (ShapeItem overrides this).
func _eye_tooltip() -> String:
	return PanelRow.eye_hint(false)


func _get_tooltip(at_position: Vector2) -> String:
	if _eye_rect().has_point(at_position):
		return _eye_tooltip()
	return tooltip_text


## The eye was pressed: Ctrl solos this row, a plain press flips visibility and reports it.
func _eye_pressed(mb: InputEventMouseButton) -> void:
	if mb.ctrl_pressed:
		solo_requested.emit()
	else:
		_toggle_eye()


func _toggle_eye() -> void:
	_visible_on = not _visible_on
	toggled_visible.emit(_visible_on)
	queue_redraw()


## Shift / ctrl / alt on a left press: range, toggle, sibling select. True when one fired.
func _modifier_click(mb: InputEventMouseButton) -> bool:
	if mb.shift_pressed:
		range_select_requested.emit()
		return true
	if mb.ctrl_pressed:
		multi_toggle_requested.emit()
		return true
	if mb.alt_pressed:
		alt_select_requested.emit()
		return true
	return false
