class_name LayersHoverCard
extends RefCounted
## The Layers panel's hover card: a ShapeHoverCard shown after a short dwell on a tile or a row's icon, with the content
## (picture, title, size / count lines) each kind of item answers with. A friend of the panel: it reads the panel's
## document and composite-icon keys. .claude/docs/LAYERS_PANEL.md

const CARD_DWELL_SEC := 0.35
const CARD_POLL_SEC := 0.15  # a list row: re-check while hovered until the mouse is on its icon

## The hover card (ShapeHoverCard): shown after CARD_DWELL_SEC on a tile or a row's icon.
var card := ShapeHoverCard.new()
var timer := Timer.new()
var watched: WeakRef  # the item the dwell is running for

var _panel: LayersPanel


func _init(owner: LayersPanel) -> void:
	_panel = owner
	owner.add_child(card)
	timer.one_shot = true
	timer.timeout.connect(_on_timer)
	owner.add_child(timer)


## An item was entered: (re)starts the dwell for it, hiding any card shown for another one.
func arm(item: Control) -> void:
	card.hide_card()
	watched = weakref(item)
	if timer.is_inside_tree():
		timer.start(CARD_DWELL_SEC)


## An item was left: the card (or the dwell) for it goes.
func disarm(item: Control) -> void:
	var cur := current()
	if cur == null or cur == item:
		hide()


## Hides the card and cancels any dwell -- a press, a drag, a scroll, a refresh.
func hide() -> void:
	if timer.is_inside_tree():
		timer.stop()
	card.hide_card()
	watched = null


func current() -> Control:
	return watched.get_ref() as Control if watched != null else null


## The dwell ran out: shows the card if the mouse is still on the item -- on a list row, on its icon
## (re-checked while it stays hovered: scanning names must not pop cards over the canvas).
func _on_timer() -> void:
	var item := current()
	if item == null or not item.is_inside_tree() or not (item as PanelRow)._hovered:
		hide()
		return
	if not try_show(item, item.get_local_mouse_position()):
		timer.start(CARD_POLL_SEC)


## Shows `item`'s card if `local_mouse` is on its hot spot (`hot_rect`); false when it is not
## (the caller keeps polling). An item with no picture yet shows nothing, but counts as handled.
func try_show(item: Control, local_mouse: Vector2) -> bool:
	var hot := hot_rect(item)
	if not hot.has_point(local_mouse):
		return false
	var data := content(item)
	if data.is_empty():
		return true
	card.show_card(Rect2(item.get_global_rect().position + hot.position, hot.size), _panel.get_global_rect().position.x,
		data["parts"], data["title"], data["lines"])
	return true


## Where on `item` the card answers: a row's icon, a whole tile.
func hot_rect(item: Control) -> Rect2:
	if item is LayerShapeRow:
		return (item as LayerShapeRow).icon_rect()
	if item is LayerLineRow:
		return (item as LayerLineRow).icon_rect()
	if item is LayerRow:
		return (item as LayerRow).icon_rect()
	return Rect2(Vector2.ZERO, item.size)


## `{"parts", "title", "lines"}` for `item`'s card, `{}` when it has no picture yet.
func content(item: Control) -> Dictionary:
	if item is ShapeItem:
		var si := item as ShapeItem
		if not si.look.has_art():
			return {}
		var lines := PackedStringArray([si.look.size_text(), layer_path(si.layer_id)])
		var badges := si._badge_tooltip()
		if not badges.is_empty():
			lines.append(badges)
		var parts: Array[Dictionary] = [look_part(si.look)]
		return {"parts": parts, "title": si._name, "lines": lines}
	if item is LineItem:
		var li := item as LineItem
		if not li.look.has_art():
			return {}
		var parts: Array[Dictionary] = [look_part(li.look)]
		return {"parts": parts, "title": li._name, "lines": PackedStringArray(["Line  ·  " + li.look.size_text(), layer_path(li.layer_id)])}
	if item is LayerRow:
		var row := item as LayerRow
		var parts := row.icon_parts()
		var box := ThumbnailPainter.union_bbox(parts)
		if not box.has_area():
			return {}
		var shapes := 0
		var lines_n := 0
		for key: String in _panel._thumb.icon_keys.get(row.layer_id, []):
			if key.begins_with("S:"):
				shapes += 1
			else:
				lines_n += 1
		var count := "%d shape%s" % [shapes, "" if shapes == 1 else "s"]
		if lines_n > 0:
			count += ", %d line%s" % [lines_n, "" if lines_n == 1 else "s"]
		return {"parts": parts, "title": layer_path(row.layer_id),
			"lines": PackedStringArray([count, "%s×%s cells" % [TileLook._cells(box.size.x), TileLook._cells(box.size.y)]])}
	return {}


static func look_part(look: TileLook) -> Dictionary:
	return {"art": look.art, "bbox": look.bbox, "lum": look.lum, "area": 1.0}


## "Layer" or "Parent / Sub-layer" -- where a unit lives.
func layer_path(layer_id: int) -> String:
	var l: LayerData = _panel._doc.layers.get_layer(layer_id) if _panel._doc != null else null
	if l == null:
		return ""
	var parent: LayerData = _panel._doc.layers.get_layer(l.parent_id) if l.parent_id != -1 else null
	return l.name if parent == null else "%s / %s" % [parent.name, l.name]
