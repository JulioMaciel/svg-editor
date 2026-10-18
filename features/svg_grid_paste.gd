class_name SvgGridPaste
extends RefCounted
## Paste SVG into an OPEN GRID asset: the clipboard's SVG is converted by the one pipeline (`SvgGridPipeline.run`) at the
## asset's own cell size (scale 1.0, no frame fit) and its shapes and Lines land on a layer of that asset, holes as rings,
## outlines as Outlines (.claude/docs/SVG_ASSETS.md "Paste SVG into a grid asset"). Pure -- no UI, history or store: the
## shell plans, checks the refusal, then wraps `land` in one undo step. SVG groups do not become layers here: the art lands
## flat on the one layer, each group's opacity and visibility carried onto its shapes.

## {"grid": AssetDocument (null when refused), "warnings": Array[String], "report": Dictionary, "refusal": String}.
## `refusal` is empty when there is something to land. `tree` is not mutated.
static func plan(tree: SvgTree, doc: AssetDocument) -> Dictionary:
	var src := AssetDocument.new()
	src.make_svg()
	src.px_per_cell = doc.px_per_cell
	src.svg = tree
	var res := SvgGridPipeline.run(src, 1.0)
	var grid: AssetDocument = res["doc"]
	var refusal := ""
	if grid == null:
		refusal = "the SVG could not be converted"
	elif grid.faces.ids().is_empty() and grid.lines.ids().is_empty():
		refusal = "the SVG has nothing the 0.1 grid can hold"
	return {"grid": grid, "warnings": res["warnings"], "report": res["report"], "refusal": refusal}


## Copies every shape and Line of `grid` (a `plan` result) onto `layer_id` of `doc`, in paint order, and returns the new
## ids ({"vertices","edges","faces","lines"}, the shape `ClipboardOps.paste_selection` returns). Shape names are made
## unique in the layer, Line names too. The caller owns `begin_change`/`end_change`.
static func land(doc: AssetDocument, grid: AssetDocument, layer_id: int) -> Dictionary:
	var face_ids: Array[int] = []
	var line_ids: Array[int] = []
	var looks: Dictionary[int, Dictionary] = {}
	for lid in grid.layers.order():
		looks[lid] = _look(grid, lid)
		face_ids.append_array(grid.faces.ids_in_layer(lid))
		line_ids.append_array(grid.lines.ids_in_layer(lid))
	var blob := ClipboardOps.copy_ids(grid, grid.vertices.ids(), grid.edges.ids(), face_ids, line_ids)
	if blob.is_empty():
		return {"vertices": [], "edges": [], "faces": [], "lines": []}
	var made := ClipboardOps.paste_selection(doc, blob, layer_id, Vector2i.ZERO)
	var new_faces: Array = made["faces"]
	for i in face_ids.size():
		_finish_face(doc, grid.faces.get_face(face_ids[i]), int(new_faces[i]), layer_id, looks)
	var new_lines: Array = made["lines"]
	for i in line_ids.size():
		_finish_line(doc, grid.lines.get_line(line_ids[i]), int(new_lines[i]), layer_id, looks)
	return made


## What a source layer hands its shapes: {"alpha": its opacity times every ancestor's, "hidden": it or an ancestor hidden}.
static func _look(grid: AssetDocument, layer_id: int) -> Dictionary:
	var alpha := 1.0
	var hidden := false
	var id := layer_id
	var steps := LayerStore.MAX_DEPTH
	while id != -1 and grid.layers.has(id) and steps > 0:
		steps -= 1
		var l := grid.layers.get_layer(id)
		alpha *= l.opacity
		hidden = hidden or not l.visible
		id = l.parent_id
	return {"alpha": alpha, "hidden": hidden}


## What `ClipboardOps.paste_selection` does not carry: the name (unique in the layer), the eye, the tint flag, and the
## source layer's opacity multiplied into the fill, gradient stops and Outline colour.
static func _finish_face(doc: AssetDocument, src: FaceData, fid: int, layer_id: int,
		looks: Dictionary[int, Dictionary]) -> void:
	var look: Dictionary = looks[src.layer]
	var alpha: float = look["alpha"]
	var f := doc.faces.get_face(fid)
	f.name = ShapeNaming.dedupe_shape_sibling_name(doc, layer_id, fid, src.name)
	f.hidden = src.hidden or bool(look["hidden"])
	f.tint_target = src.tint_target
	if is_equal_approx(alpha, 1.0):
		return
	doc.faces.set_fill(fid, Color(f.fill.r, f.fill.g, f.fill.b, f.fill.a * alpha))
	if f.gradient != null:
		for s in f.gradient.stops:
			s.color.a *= alpha
		doc.faces.set_gradient(fid, f.gradient)
	if f.has_outline():
		doc.faces.set_outline(fid, f.outline_width,
			Color(f.outline_color.r, f.outline_color.g, f.outline_color.b, f.outline_color.a * alpha),
			f.outline_align, f.outline_join)


static func _finish_line(doc: AssetDocument, src: LineData, lid: int, layer_id: int,
		looks: Dictionary[int, Dictionary]) -> void:
	var look: Dictionary = looks[src.layer]
	var alpha: float = look["alpha"]
	var l := doc.lines.get_line(lid)
	var taken := PackedStringArray()
	for other in doc.lines.ids_in_layer(layer_id):
		if other != lid and not doc.lines.get_line(other).name.is_empty():
			taken.append(doc.lines.get_line(other).name)
	doc.lines.set_name(lid, ShapeNaming.unique_child_name(taken, src.name) if not src.name.is_empty() else "")
	doc.lines.set_hidden(lid, src.hidden or bool(look["hidden"]))
	if not is_equal_approx(alpha, 1.0):
		doc.lines.set_outline(lid, l.outline_width,
			Color(l.outline_color.r, l.outline_color.g, l.outline_color.b, l.outline_color.a * alpha),
			l.outline_join, l.outline_cap)
