class_name LineTile
extends LineItem
## A Line (.claude/docs/LINES.md) in the Layers panel's grid view: its stroke band (`ShapeThumbnail
## .build_line`) fitted to the tile's square, in its layer's `TileFlow` after the shape tiles (the
## list's own order). Same gestures as the list's `_LineRow` (`LineItem`): press, ctrl/shift/alt, eye
## (top-right corner), right-click menu, top-level rename. No drag -- a Line row doesn't drag either --
## and no preview alpha. The chrome and thumbnail state are `TileLook`, shared with `ShapeTile`. See
## .claude/docs/LAYERS_PANEL.md "Grid view".

var look := TileLook.new()


func _init() -> void:
	super()  # PanelRow's hover wiring
	custom_minimum_size = Vector2.ZERO  # TileFlow sets the size


## The Line's thumbnail -- a `ShapeThumbnail.build_line` result.
func set_thumb(thumb: Dictionary) -> void:
	look.set_thumb(thumb)
	queue_redraw()


func set_pending(on: bool) -> void:
	look.pending = on
	queue_redraw()


func set_extent(cells: float) -> void:
	if is_equal_approx(look.extent, cells):
		return
	look.extent = cells
	queue_redraw()


func has_art() -> bool:
	return look.has_art()


func _eye_rect() -> Rect2:
	return TileLook.eye_rect(size)


func _rename_rect() -> Rect2:
	return TileLook.rename_rect(size)


func _rename_top_level() -> bool:
	return true


## Name, then the Line's extent in cells.
func tooltip_body() -> String:
	var cells := look.size_text()
	return _name if cells.is_empty() else "%s  ·  %s" % [_name, cells]


func _draw() -> void:
	tooltip_text = tooltip_body()
	look.draw_base(self, size, _is_active, _hovered, (1.0 if _visible_on else TileLook.HIDDEN_ALPHA) * _preview_alpha)
	TileLook.draw_eye_corner(self, size, _hovered or not _visible_on, _visible_on, _preview_alpha)
	look.draw_marks(self, size, _is_active, -1, _warning_text != "", _highlighted)
	if _warning_text != "":
		tooltip_text += "\n" + _warning_text


## A Line never drags -- neither does its list row.
func _get_drag_data(_at_position: Vector2) -> Variant:
	return null


## Eye corner first (left toggles; a right click anywhere opens the Line menu), else modifier clicks.
func _pre_input(mb: InputEventMouseButton) -> bool:
	if mb.button_index == MOUSE_BUTTON_RIGHT:
		context_requested.emit(get_screen_position() + mb.position)
		return true
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return false
	if _eye_rect().has_point(mb.position):
		_toggle_eye()
		return true
	return _modifier_click(mb)
