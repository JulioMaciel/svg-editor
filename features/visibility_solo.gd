class_name VisibilitySolo
extends RefCounted
## Ctrl+click on a Layers-panel eye: keeps the clicked row -- and the whole multi-select it sits in --
## visible and hides everything else. The inverse of a plain eye click, built from the very flags those
## handlers set (`LayerStore.set_visible`, `TopologyOps.set_shape_hidden`, `LineStore.set_hidden`), so the
## two can never drift. See .claude/docs/LAYERS_PANEL.md "Ctrl+click an eye". Pure: no UI, no history.
##
## "Everything else" is hidden at the highest level that does it, so a restore is as short as the hide:
## - a layer holding no target (and not under one) is hidden outright -- its sub-layers and shapes keep
##   their own flags, so one click on its eye brings it back as it was;
## - a layer a target lives on or under (and its parent) is forced visible, and every shape/Line on it
##   that is no target hides one by one;
## - a layer named outright stays as it is under the same rule a plain click follows: its eye is the
##   layer's own flag, so everything inside it (sub-layers, shapes, Lines) is left untouched.
## A shape is its whole unit -- primary, parts, Border -- through `set_shape_hidden`'s cascade.


## What keeping `targets` (`{layers, shapes, lines}`: layer ids, shape seed ids, Line ids) visible changes:
## `{layers_show, layers_hide, shapes_show, shapes_hide, lines_show, lines_hide}`, each an `Array[int]` of
## the ones whose state is NOT already right (all empty = nothing to do). A target that names nothing
## alive plans nothing -- a stale click must never hide the whole document.
static func plan(doc: AssetDocument, targets: Dictionary) -> Dictionary:
	var layers_show: Array[int] = []
	var layers_hide: Array[int] = []
	var shapes_show: Array[int] = []
	var shapes_hide: Array[int] = []
	var lines_show: Array[int] = []
	var lines_hide: Array[int] = []
	var out := {"layers_show": layers_show, "layers_hide": layers_hide, "shapes_show": shapes_show,
		"shapes_hide": shapes_hide, "lines_show": lines_show, "lines_hide": lines_hide}
	if doc == null or doc.is_svg():
		return out
	var keep_layers := _live_layers(doc, targets.get("layers", []))
	var keep_shapes := _live_shapes(doc, targets.get("shapes", []))
	var keep_lines := _live_lines(doc, targets.get("lines", []))
	if keep_layers.is_empty() and keep_shapes.is_empty() and keep_lines.is_empty():
		return out

	# Layers a target lives on or under (forced visible), and the subtrees left exactly as they are.
	var path: Dictionary = {}
	var alone: Dictionary = {}  # named layers and their sub-layers: nothing inside changes
	for lid in keep_layers:
		_mark_path(doc, lid, path)
		alone[lid] = true
		for child in doc.layers.children_of(lid):
			alone[child] = true
	for seed_id in keep_shapes:
		_mark_path(doc, doc.faces.get_face(seed_id).layer, path)
	for line_id in keep_lines:
		_mark_path(doc, doc.lines.get_line(line_id).layer, path)

	for lid in doc.layers.order():
		var l := doc.layers.get_layer(lid)
		if path.has(lid):
			if not l.visible:
				layers_show.append(lid)
		elif alone.has(lid):
			continue
		elif (l.parent_id == -1 or not doc.layers.has(l.parent_id) or path.has(l.parent_id)) and l.visible:
			layers_hide.append(lid)  # a sub-layer of a hidden layer rides on it

	var borders := TopologyOps.borders_by_parent(doc)
	var parts := TopologyOps.parts_by_primary(doc)
	var kept: Dictionary = {}
	for seed_id in keep_shapes:
		kept[seed_id] = true
		if _any_member(doc, seed_id, borders, parts, true):
			shapes_show.append(seed_id)
	for fid in doc.faces.ids():
		var f := doc.faces.get_face(fid)
		if f.part_of != -1 or f.border_of != -1 or kept.has(fid):
			continue  # parts and Borders ride on their primary's cascade
		if path.has(f.layer) and not alone.has(f.layer) and _any_member(doc, fid, borders, parts, false):
			shapes_hide.append(fid)
	# A kept Border shares its parent's hide cascade: when the parent goes, show the Border again after it.
	for seed_id in keep_shapes:
		var f := doc.faces.get_face(seed_id)
		if f.border_of != -1 and shapes_hide.has(TopologyOps.compound_primary(doc, f.border_of)) \
				and not shapes_show.has(seed_id):
			shapes_show.append(seed_id)

	var kept_lines: Dictionary = {}
	for line_id in keep_lines:
		kept_lines[line_id] = true
		if doc.lines.get_line(line_id).hidden:
			lines_show.append(line_id)
	for line_id in doc.lines.ids():
		var l := doc.lines.get_line(line_id)
		if not kept_lines.has(line_id) and path.has(l.layer) and not alone.has(l.layer) and not l.hidden:
			lines_hide.append(line_id)
	return out


## Whether `changes` (a `plan` result) changes nothing.
static func is_empty(changes: Dictionary) -> bool:
	for key in changes:
		if not (changes[key] as Array).is_empty():
			return false
	return true


## Writes `changes` (a `plan` result). Hides run first, shows last: a kept Border is re-shown after its
## parent's cascade.
static func apply(doc: AssetDocument, changes: Dictionary) -> void:
	var layers_show: Array[int] = changes["layers_show"]
	var layers_hide: Array[int] = changes["layers_hide"]
	var shapes_show: Array[int] = changes["shapes_show"]
	var shapes_hide: Array[int] = changes["shapes_hide"]
	var lines_show: Array[int] = changes["lines_show"]
	var lines_hide: Array[int] = changes["lines_hide"]
	for lid in layers_hide:
		doc.layers.set_visible(lid, false)
	for lid in layers_show:
		doc.layers.set_visible(lid, true)
	for seed_id in shapes_hide:
		TopologyOps.set_shape_hidden(doc, seed_id, true)
	for line_id in lines_hide:
		doc.lines.set_hidden(line_id, true)
	for seed_id in shapes_show:
		TopologyOps.set_shape_hidden(doc, seed_id, false)
	for line_id in lines_show:
		doc.lines.set_hidden(line_id, false)


## `lid` and every layer above it, into `path`.
static func _mark_path(doc: AssetDocument, lid: int, path: Dictionary) -> void:
	var l := doc.layers.get_layer(lid)
	while l != null and not path.has(l.id):
		path[l.id] = true
		l = doc.layers.get_layer(l.parent_id)


## Whether any face of the shape unit rooted at `seed_id` -- the primary, each part, and every one's
## Border -- is hidden (`hidden`) or shown (not `hidden`). `borders` / `parts` are the batched
## `TopologyOps.borders_by_parent` / `parts_by_primary` maps.
static func _any_member(doc: AssetDocument, seed_id: int, borders: Dictionary, parts: Dictionary, hidden: bool) -> bool:
	var members: Array[int] = [seed_id]
	for pid in parts.get(seed_id, []):
		members.append(int(pid))
	for fid in members:
		if doc.faces.get_face(fid).hidden == hidden:
			return true
		var border_id: int = borders.get(fid, -1)
		if border_id != -1 and doc.faces.get_face(border_id).hidden == hidden:
			return true
	return false


static func _live_layers(doc: AssetDocument, ids: Array) -> Array[int]:
	var out: Array[int] = []
	for id in ids:
		if doc.layers.has(int(id)) and not out.has(int(id)):
			out.append(int(id))
	return out


## Shape seeds alive in `doc`, a compound's part resolved to its primary (the unit a panel row shows).
static func _live_shapes(doc: AssetDocument, ids: Array) -> Array[int]:
	var out: Array[int] = []
	for id in ids:
		if not doc.faces.has(int(id)):
			continue
		var seed_id := TopologyOps.compound_primary(doc, int(id))
		if not out.has(seed_id):
			out.append(seed_id)
	return out


static func _live_lines(doc: AssetDocument, ids: Array) -> Array[int]:
	var out: Array[int] = []
	for id in ids:
		if doc.lines.has(int(id)) and not out.has(int(id)):
			out.append(int(id))
	return out
