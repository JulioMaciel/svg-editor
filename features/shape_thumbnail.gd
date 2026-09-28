class_name ShapeThumbnail
extends RefCounted
## One shape unit's art for the Layers panel's grid view (`ShapeTile`): the unit's member faces (a
## compound's primary and parts, or a lone Border) as `FlatArt` -- fill then stroke band, the fill
## chain Fit Canvas's ghost and the canvas share -- plus its bounding box, so the tile can fit ANY
## shape to one uniform square (big shapes scale down, small ones up). Pure: document in, art out.
##
## `hidden` is ignored (the tile dims a hidden shape itself) and layer opacity is not applied: a
## thumbnail shows the shape, not how the layer currently composites it.
##
## Built through `Cache`, keyed by an exact `signature` of everything the build reads, because the
## panel rebuilds every row on every document change -- re-sampling and re-triangulating every shape
## per edit is exactly the per-refresh cost CLAUDE.md "Face polygons are tessellated ... once" rules out.


## `{"art": FlatArt, "bbox": Rect2}` for the unit made of `member_ids`, drawn in the layer's own paint
## order. `stroke_plan` is `CompoundStroke.plan(doc)`.
static func build(doc: AssetDocument, member_ids: Array[int], stroke_plan: Dictionary) -> Dictionary:
	var art := FlatArt.new()
	for fid in paint_order(doc, member_ids):
		art.push_face(doc, fid, 1.0, stroke_plan)
	return {"art": art, "bbox": art.bounds()}


## `member_ids` sorted into their layer's paint order (back to front). A lone face skips the scan.
static func paint_order(doc: AssetDocument, member_ids: Array[int]) -> Array[int]:
	if member_ids.size() < 2:
		return member_ids.duplicate()
	var f := doc.faces.get_face(member_ids[0])
	if f == null:
		return member_ids.duplicate()
	var wanted: Dictionary[int, bool] = {}
	for fid in member_ids:
		wanted[fid] = true
	var out: Array[int] = []
	for fid in doc.faces.ids_in_layer(f.layer):
		if wanted.has(fid):
			out.append(fid)
	return out


## Exact (unhashed) fingerprint of everything `build` reads for the unit: its member ids, each
## member's corner positions and the curve of the edge on each loop side, and its paint (fill or
## gradient stops, stroke colour/width/align/join). Same idea as `CanvasView._face_signature`, minus
## the zoom term -- a thumbnail's sampling never depends on the view.
static func signature(doc: AssetDocument, member_ids: Array[int]) -> PackedFloat32Array:
	var sig := PackedFloat32Array()
	var verts := doc.vertices
	var edges := doc.edges
	for fid in member_ids:
		var f := doc.faces.get_face(fid)
		sig.append(float(fid))
		if f == null:
			sig.append(-1.0)
			continue
		var loop := f.loop
		var n := loop.size()
		sig.append(float(n))
		for i in n:
			var va := int(loop[i])
			var pa := verts.get_pos(va)
			sig.append(pa.x)
			sig.append(pa.y)
			var eid := edges.find_between(va, int(loop[(i + 1) % n]))
			if eid == -1:
				sig.append(-1.0)
				continue
			var e := edges.get_edge(eid)
			sig.append(float(e.curve))
			if e.curve == EdgeData.CurveKind.STRAIGHT:
				continue
			# Which end the edge starts at flips the sampled direction, so it is part of the shape.
			sig.append(float(e.a))
			var c1 := e.effective_cp1()
			var c2 := e.effective_cp2()
			sig.append_array(PackedFloat32Array([c1.x, c1.y, c2.x, c2.y]))
		_append_color(sig, f.fill)
		if f.gradient != null:
			sig.append(float(f.gradient.stops.size()))
			for s in f.gradient.stops:
				sig.append(s.offset)
				_append_color(sig, s.color)
		else:
			sig.append(-1.0)
		sig.append(f.stroke_width)
		if f.stroke_width > 0.0:
			_append_color(sig, f.stroke_color)
			sig.append(float(f.stroke_align))
			sig.append(float(f.stroke_join))
	return sig


static func _append_color(sig: PackedFloat32Array, c: Color) -> void:
	sig.append_array(PackedFloat32Array([c.r, c.g, c.b, c.a]))


## Per-document thumbnail cache, keyed by the unit's seed face id. Rebuilds a unit only when its
## `signature` changed; forgets everything when handed a different document (face ids restart from 1
## in every AssetDocument, so a stale entry would show another asset's shape).
class Cache extends RefCounted:
	var _entries: Dictionary[int, Dictionary] = {}  # seed id -> {"sig", "thumb"}
	var _doc_id := 0
	var builds := 0  # rebuild counter -- lets tests and the bench see a hit from a miss

	## The unit's `build` result, from cache when nothing it reads changed. `plan_memo` is a pass-scoped
	## `{}` the caller keeps across one refresh: `CompoundStroke.plan` is computed into it on the first
	## miss only, so an all-hit pass never walks the store for it.
	func fetch(doc: AssetDocument, seed_id: int, member_ids: Array[int], plan_memo: Dictionary) -> Dictionary:
		if doc.get_instance_id() != _doc_id:
			_entries.clear()
			_doc_id = doc.get_instance_id()
		var sig := ShapeThumbnail.signature(doc, member_ids)
		var entry: Dictionary = _entries.get(seed_id, {})
		if not entry.is_empty() and entry["sig"] == sig:
			return entry["thumb"]
		if not plan_memo.has("plan"):
			plan_memo["plan"] = CompoundStroke.plan(doc)
		var thumb := ShapeThumbnail.build(doc, member_ids, plan_memo["plan"])
		_entries[seed_id] = {"sig": sig, "thumb": thumb}
		builds += 1
		return thumb

	## Drops entries whose seed face is gone -- skipped while the count cannot exceed the store's.
	func prune(doc: AssetDocument) -> void:
		if _entries.size() <= doc.faces.size():
			return
		for seed_id: int in _entries.keys():
			if doc.faces.get_face(seed_id) == null:
				_entries.erase(seed_id)

	func clear() -> void:
		_entries.clear()
		_doc_id = 0

	func size() -> int:
		return _entries.size()
