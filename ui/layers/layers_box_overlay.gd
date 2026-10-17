class_name LayersBoxOverlay
extends Control
## The rubber band, drawn top-level in window coordinates over the dock.

var _rect := Rect2()

func _init() -> void:
	top_level = true
	z_index = 5
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false

func show_rect(r: Rect2) -> void:
	_rect = r
	global_position = Vector2.ZERO
	if is_inside_tree():
		size = get_viewport_rect().size
	visible = true
	queue_redraw()

func hide_rect() -> void:
	visible = false

func rect() -> Rect2:
	return _rect

func _draw() -> void:
	draw_rect(_rect, ThemeProvider.COLOR_SELECT_BOX)
	draw_rect(_rect, ThemeProvider.COLOR_SELECT_BOX_BORDER, false, 1.0)
