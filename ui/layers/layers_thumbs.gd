class_name LayersThumbs
extends RefCounted
## The Layers panel's pictures: the per-shape thumbnail cache, the scheduler that builds them, one pass's cache lookups and the
## layer composite icons. A friend of the panel: it reads the document, the live items and the panel's layer shapes.
## .claude/docs/LAYERS_PANEL.md "Grid view"

## Grid view's per-shape art, rebuilt only when a shape's own geometry or paint changed.
var cache := ShapeThumbnail.Cache.new()

## Builds missing / stale art a few ms per frame, on-screen items first (see ThumbnailScheduler) --
## a refresh never builds a thumbnail itself.
var scheduler := ThumbnailScheduler.new()

## One refresh pass's memo for the thumbnail cache (each layer's paint order, see
## ShapeThumbnail.paint_order) -- read once per layer per pass however many compounds it holds.
var memo: Dictionary = {}

## One pass's cache lookups, "S:<seed>" / "L:<line>" -> `Cache.lookup` result: a unit is shown by its
## row or tile AND by its layer's composite icon, and must be looked up (fingerprinted) once.
var hits: Dictionary[String, Dictionary] = {}

## Each layer's composite-icon units in paint order ("S:<seed>" / "L:<line>"), and the reverse map a
## landing thumbnail uses to find the icons it belongs to. Rebuilt every pass.
var icon_keys: Dictionary[int, Array] = {}

var icon_layers_of: Dictionary[String, Array] = {}

## Layers whose composite icon must be redrawn once the landing thumbnails of this frame are in.
var dirty_icons: Dictionary[int, bool] = {}

var _panel: LayersPanel


func _init(owner: LayersPanel) -> void:
	_panel = owner


## This pass's cache lookup of shape unit `seed_id` -- once per pass however many pictures show it; a
## missing or stale unit is queued on the scheduler (re-queued with `item`, when given, so an on-screen
## row or tile builds first).
func shape_hit(seed_id: int, members: Array[int], item: Control) -> Dictionary:
	var key := "S:%d" % seed_id
	var hit: Dictionary = hits.get(key, {})
	if hit.is_empty():
		hit = cache.lookup(_panel._doc, seed_id, members, memo)
		hits[key] = hit
	if not bool(hit["fresh"]) and (item != null or not scheduler.is_queued("shape", seed_id)):
		scheduler.request_shape(_panel._doc, seed_id, members, item)
	return hit


## `_shape_hit`'s Line twin.
func line_hit(line_id: int, item: Control) -> Dictionary:
	var key := "L:%d" % line_id
	var hit: Dictionary = hits.get(key, {})
	if hit.is_empty():
		hit = cache.lookup_line(_panel._doc, line_id)
		hits[key] = hit
	if not bool(hit["fresh"]) and (item != null or not scheduler.is_queued("line", line_id)):
		scheduler.request_line(_panel._doc, line_id, item)
	return hit


static func members_of(entry: Dictionary) -> Array[int]:
	var members: Array[int] = []
	for m: int in (entry["member_ids"] as Array):
		members.append(m)
	return members


## Layer `layer_id`'s composite icon: every unit of the layer and of its sub-layers, in paint order
## (layers bottom-first, a unit's Outline already behind its own shape, a layer's Lines above its faces),
## drawn from the cache as the pictures land. Records which units the icon holds, so a landing redraws it.
func fill_layer_icon(row: LayerRow, layer_id: int) -> void:
	var keys: Array[String] = []
	var family: Dictionary[int, bool] = {layer_id: true}
	for sub_id in _panel._doc.layers.children_of(layer_id):
		family[sub_id] = true
	for lid in _panel._doc.layers.order():  # bottom-first: paint order
		if not family.has(lid):
			continue
		for shape in _panel._refresh_layer_shapes(lid):
			var seed_id: int = shape["seed_id"]
			shape_hit(seed_id, members_of(shape), null)
			keys.append("S:%d" % seed_id)
		for line_id in _panel._doc.lines.ids_in_layer(lid):
			line_hit(line_id, null)
			keys.append("L:%d" % line_id)
	icon_keys[layer_id] = keys
	for key in keys:
		if not icon_layers_of.has(key):
			icon_layers_of[key] = []
		(icon_layers_of[key] as Array).append(layer_id)
	set_layer_icon(row, keys)


## Draws layer `row`'s composite from whatever the cache holds for `keys` now.
func set_layer_icon(row: LayerRow, keys: Array) -> void:
	var parts: Array[Dictionary] = []
	var pending := false
	for key: String in keys:
		var id := int(key.substr(2))
		var thumb: Dictionary = cache.cached(id) if key.begins_with("S:") else cache.cached_line(id)
		if not thumb.is_empty():
			parts.append(thumb)
		if scheduler.is_queued("shape" if key.begins_with("S:") else "line", id):
			pending = true
	row.set_icon(parts, pending)


## A thumbnail landed (ThumbnailScheduler): every live picture of that unit takes it -- its row or
## tile (and that tile's grid, when the relative scale may have moved), and, once per frame, every
## layer composite that holds it.
func on_built(kind: String, id: int, thumb: Dictionary) -> void:
	for child in _panel._items():
		var look: TileLook = null
		if kind == "shape" and child is ShapeItem and (child as ShapeItem).seed_id == id:
			(child as ShapeItem).set_thumb(thumb)
			look = (child as ShapeItem).look
		elif kind == "line" and child is LineItem and (child as LineItem).line_id == id:
			(child as LineItem).set_thumb(thumb)
			look = (child as LineItem).look
		if look != null and child.get_parent() is TileFlow:
			_panel._apply_extent(child.get_parent() as TileFlow)
	var key := ("S:%d" if kind == "shape" else "L:%d") % id
	for layer_id: int in icon_layers_of.get(key, []):
		dirty_icons[layer_id] = true
	if not dirty_icons.is_empty():
		update_dirty_icons.call_deferred()


func update_dirty_icons() -> void:
	for layer_id: int in dirty_icons:
		var row := _panel._layer_row_for(layer_id)
		if row != null:
			set_layer_icon(row, icon_keys.get(layer_id, []))
	dirty_icons.clear()
