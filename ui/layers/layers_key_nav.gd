class_name LayersKeyNav
extends RefCounted
## Arrow-key navigation over the Layers panel (editor_shell asks `try_navigate` before its shortcut dispatch): the cursor
## item and the geometry walk. A friend of the panel: it selects through the panel's range / single select.
## .claude/docs/LAYERS_PANEL.md

## The item the last arrow key landed on -- where the next one starts (a shift-range keeps its anchor
## at the panel's `sel.range_anchor` while this moves).
var cursor: Dictionary = {}

var _panel: LayersPanel


func _init(owner: LayersPanel) -> void:
	_panel = owner


## Arrow keys over the panel (editor_shell calls this before its shortcut dispatch, like F2): Up / Down
## move to the nearest item above / below (rows, and tiles by column -- geometry, so it crosses from a
## grid to the next layer row), Left / Right to the previous / next item in on-screen order (a grid
## row-major). A plain arrow selects the item as a click would; Shift extends a range from the anchor.
## Returns false -- the key goes on to the canvas nudge -- unless the mouse is over the panel.
func try_navigate(k: InputEventKey) -> bool:
	if not _panel._mouse_over or _panel._doc == null or k.ctrl_pressed or k.alt_pressed or k.meta_pressed:
		return false
	var dir := Vector2i.ZERO
	match k.keycode:
		KEY_UP:
			dir = Vector2i(0, -1)
		KEY_DOWN:
			dir = Vector2i(0, 1)
		KEY_LEFT:
			dir = Vector2i(-1, 0)
		KEY_RIGHT:
			dir = Vector2i(1, 0)
	if dir == Vector2i.ZERO:
		return false
	var items := on_screen()
	if items.is_empty():
		return false
	var cur := find_item(items, cursor)
	if cur == null:
		cur = find_item(items, _panel.sel.range_anchor)
	if cur == null:
		for it in items:
			if (it as PanelRow).is_row_active():
				cur = it
				break
	var target: Control = null
	if cur == null:
		target = items[0]
	elif dir.y == 0:
		var i := items.find(cur) + dir.x
		target = items[i] if i >= 0 and i < items.size() else null
	else:
		target = vertical(cur, items, dir.y)
	if target == null:
		return true  # at an edge: consumed, nothing moves
	var id := LayersIdentity.of(target)
	if k.shift_pressed:
		if _panel.sel.range_anchor.is_empty() and cur != null:
			_panel.sel.range_anchor = LayersIdentity.of(cur)
		_panel.sel.range_select(id)
	else:
		_panel.sel.select_single(id)
	cursor = id
	_panel._scroll_row_into_view(target)
	return true


## Every selectable item on screen (layer rows, shape and Line rows/tiles), in on-screen order.
func on_screen() -> Array[Control]:
	var out: Array[Control] = []
	for child in _panel._items():
		if (child is LayerRow or child is ShapeItem or child is LineItem) and (child as Control).is_visible_in_tree():
			out.append(child)
	return out


func find_item(items: Array[Control], identity: Dictionary) -> Control:
	if identity.is_empty():
		return null
	for it in items:
		if LayersIdentity.same(LayersIdentity.of(it), identity):
			return it
	return null


## The nearest item above (`dy` -1) or below (+1) `cur`, by global centres -- straight lines first
## (sideways distance weighs double), so a tile goes to the one in its column and the last grid row
## to the next layer row.
func vertical(cur: Control, items: Array[Control], dy: int) -> Control:
	var c := cur.get_global_rect().get_center()
	var best: Control = null
	var best_score := INF
	for it in items:
		if it == cur:
			continue
		var p := it.get_global_rect().get_center()
		var along := (p.y - c.y) * float(dy)
		if along <= 1.0:
			continue
		var score := along + absf(p.x - c.x) * 2.0
		if score < best_score:
			best = it
			best_score = score
	return best
