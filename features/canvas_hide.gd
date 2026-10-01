class_name CanvasHide
extends RefCounted
## Canvas middle-click: hides the shape or Line under the cursor AND every other selected shape/Line --
## the pointer twin of clicking a Layers-panel row's eye (`TopologyOps.set_shape_hidden` for a shape,
## `LineStore.set_hidden` for a Line), so the two paths can never drift. See .claude/docs/LAYERS_PANEL.md.
##
## A shape is the unit a panel row shows: a face's compound primary (a part resolves to it, and the
## cascade inside `set_shape_hidden` takes the parts and the Border with it). Selected vertices and edges
## name no whole shape, so only the selection's faces and Lines count. Pure: no UI, no history.


## What a middle-click on `hit` (a Picker result) would hide: `{shapes: Array[int], lines: Array[int]}` --
## shape seed ids and Line ids not already hidden, each once, the hit first. Both empty = nothing to do.
static func targets(doc: AssetDocument, selection: SelectionModel, hit: Dictionary) -> Dictionary:
	var shapes: Array[int] = []
	var lines: Array[int] = []
	if doc == null or doc.is_svg():
		return {"shapes": shapes, "lines": lines}
	var hit_kind: int = hit.get("kind", Picker.NONE)
	var hit_id: int = hit.get("id", -1)
	if hit_kind == SelectionModel.Kind.FACE:
		_add_shape(doc, hit_id, shapes)
	elif hit_kind == SelectionModel.Kind.LINE:
		_add_line(doc, hit_id, lines)
	elif hit_kind == SelectionModel.Kind.EDGE:
		_add_line(doc, TopologyOps.line_owning_edge(doc, hit_id), lines)  # a Line's chain edge IS the Line
	if selection != null:
		for fid in selection.of_kind(SelectionModel.Kind.FACE):
			_add_shape(doc, fid, shapes)
		for lid in selection.of_kind(SelectionModel.Kind.LINE):
			_add_line(doc, lid, lines)
	return {"shapes": shapes, "lines": lines}


## Hides what `targets` named. Returns whether anything was.
static func apply(doc: AssetDocument, plan: Dictionary) -> bool:
	var shapes: Array[int] = plan["shapes"]
	var lines: Array[int] = plan["lines"]
	for seed_id in shapes:
		TopologyOps.set_shape_hidden(doc, seed_id, true)
	for line_id in lines:
		doc.lines.set_hidden(line_id, true)
	return not shapes.is_empty() or not lines.is_empty()


static func _add_shape(doc: AssetDocument, fid: int, out: Array[int]) -> void:
	if not doc.faces.has(fid):
		return
	var seed_id := TopologyOps.compound_primary(doc, fid)
	if not out.has(seed_id) and not doc.faces.get_face(seed_id).hidden:
		out.append(seed_id)


static func _add_line(doc: AssetDocument, lid: int, out: Array[int]) -> void:
	var l := doc.lines.get_line(lid)
	if l != null and not l.hidden and not out.has(lid):
		out.append(lid)
