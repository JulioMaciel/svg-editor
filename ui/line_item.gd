class_name LineItem
extends LayersLeaf
## One Line (.claude/docs/LINES.md) in the Layers panel, whatever its layout: the list's
## `LayersPanel._LineRow` and the grid view's `LineTile` both extend this -- the Line twin of
## `ShapeItem` -- so `LayersPanel._make_line_item` fills and wires either one. A SEPARATE family from
## the shape items: line ids and face ids are different id spaces (both stores start at 1), so a shared
## item class would risk its context menu reading a Line's own id as a face id.

var line_id := -1
## The Line's thumbnail state -- a grid tile draws it as the tile, a list row as its icon.
var look := TileLook.new()


## The Line's thumbnail -- a `ShapeThumbnail.build_line` result.
func set_thumb(thumb: Dictionary) -> void:
	look.set_thumb(thumb)
	queue_redraw()


## A build is queued for this Line (keeps drawing its current art, or a placeholder).
func set_pending(on: bool) -> void:
	look.pending = on
	queue_redraw()


## Relative-scale mode: cells a whole tile spans (0 = fit its own bbox). Only a tile uses it.
func set_extent(cells: float) -> void:
	if is_equal_approx(look.extent, cells):
		return
	look.extent = cells
	queue_redraw()


func has_art() -> bool:
	return look.has_art()


func setup(p_layer_id: int, p_line_id: int, p_name: String, hidden: bool, selected: bool = false) -> void:
	layer_id = p_layer_id
	line_id = p_line_id
	_name = p_name
	_visible_on = not hidden
	_is_active = selected


func _on_row_pressed() -> void:
	DebugLog.line("[layers] line row pressed line=%d" % line_id)
	pressed.emit()
