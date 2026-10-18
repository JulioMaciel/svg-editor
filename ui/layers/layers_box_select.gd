class_name LayersBoxSelect
extends RefCounted
## Box select over the Layers panel: the press / drag / release state and the rubber band's hit test. A friend of the panel:
## it reads the list and scroll area, and commits through the panel's selection dicts and emit / persist calls.
## `LayersBoxOverlay` stays the drawn node. .claude/docs/LAYERS_PANEL.md

## Box select: a press on empty space arms it; a drag past BOX_THRESHOLD draws a rubber band that
## live-highlights the shape and Line items it touches (both views, across layers); the release
## selects them -- replacing the selection, or adding to it with Ctrl. Leaves only: layers and leaves
## never mix in this panel's selection. A plain click on empty space clears the selection. The band
## is kept in `_list` coordinates, so it survives the auto-scroll near the dock's edges.
const BOX_THRESHOLD := 4.0
const BOX_EDGE := 18.0  # auto-scroll zone at the scroll area's top and bottom
const BOX_SCROLL_STEP := 12
var press := false
var active := false
var additive := false
var start := Vector2.ZERO
var end_pos := Vector2.ZERO
var base_shapes: Dictionary = {}
var base_lines: Dictionary = {}
var overlay := LayersBoxOverlay.new()
var _panel: LayersPanel


func _init(owner: LayersPanel) -> void:
	_panel = owner


func begin(global_pos: Vector2, extend: bool) -> void:
	_panel._hover_card.hide()
	press = true
	active = false
	additive = extend
	start = _panel._to_list(global_pos)
	end_pos = start
	base_shapes = _panel._selected_shape_keys.duplicate(true) if extend else {}
	base_lines = _panel._selected_line_keys.duplicate(true) if extend else {}


func drag(global_pos: Vector2) -> void:
	end_pos = _panel._to_list(global_pos)
	if not active and start.distance_to(end_pos) < BOX_THRESHOLD:
		return
	active = true
	if _panel._scroll != null:
		var area := _panel._scroll.get_global_rect()
		if global_pos.y < area.position.y + BOX_EDGE:
			_panel._scroll.scroll_vertical -= BOX_SCROLL_STEP
		elif global_pos.y > area.end.y - BOX_EDGE:
			_panel._scroll.scroll_vertical += BOX_SCROLL_STEP
		end_pos = _panel._to_list(global_pos)
	var hit: Dictionary[Control, bool] = {}
	for item in touched():
		hit[item] = true
	for child in _panel._items():
		var id := LayersIdentity.of(child)
		match id.get("kind", ""):
			"shape":
				(child as PanelRow).set_row_active(hit.has(child as Control) or base_shapes.has(_panel._shape_key(int(id["layer_id"]), int(id["seed_id"]))))
			"line":
				(child as PanelRow).set_row_active(hit.has(child as Control) or base_lines.has(_panel._line_key(int(id["layer_id"]), int(id["line_id"]))))
			"layer":
				(child as PanelRow).set_row_active(false)
	var r := rect()
	overlay.show_rect(Rect2(_panel._list.get_global_transform() * r.position, r.size))


func finish() -> void:
	if not press:
		return
	press = false
	overlay.hide_rect()
	if not active:
		if not additive:
			_panel.clear_selection()  # a plain click on empty space
		return
	active = false
	var hits := touched()
	_panel._selected_shape_keys = base_shapes
	_panel._selected_line_keys = base_lines
	_panel._selected_layer_ids.clear()
	for item in hits:
		var id := LayersIdentity.of(item)
		if id["kind"] == "shape":
			_panel._selected_shape_keys[_panel._shape_key(int(id["layer_id"]), int(id["seed_id"]))] = {"layer_id": id["layer_id"], "seed_id": id["seed_id"]}
		elif id["kind"] == "line":
			_panel._selected_line_keys[_panel._line_key(int(id["layer_id"]), int(id["line_id"]))] = {"layer_id": id["layer_id"], "line_id": id["line_id"]}
	base_shapes = {}
	base_lines = {}
	_panel._emit_panel_selection()
	_panel._persist_state()
	_panel._deferred_refresh()
	DebugLog.line("[layers] box n=%d%s" % [hits.size(), " add" if additive else ""])


func rect() -> Rect2:
	return Rect2(start, Vector2.ZERO).expand(end_pos)


## Shape and Line items the band touches, in on-screen order.
func touched() -> Array[Control]:
	var r := rect()
	var out: Array[Control] = []
	for child in _panel._items():
		if not (child is ShapeItem or child is LineItem):
			continue
		var c := child as Control
		if Rect2(_panel._to_list(c.global_position), c.size).intersects(r, true):
			out.append(c)
	return out
