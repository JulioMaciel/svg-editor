class_name ShapeThumbnail
extends RefCounted
## Art for the Layers panel's pictures (grid tiles, list icons, layer composites, the hover card): a
## shape unit's member faces (a compound's primary and parts, plus the shape's own Border painted behind
## them), or a Line's stroke band, as `FlatArt` -- the fill chain Fit Canvas's ghost and the canvas share
## -- plus its bounding box
## (so a tile can fit ANY shape to one uniform square) and its coverage (`lum`, `area` -- the well
## colour behind it). Pure: document in, art out.
##
## A thumbnail shows the shape as it looks VISIBLE: `hidden` never changes the art (a tile dims a
## hidden shape itself), and a compound's shared stroke is grouped over every member, hidden ones
## included (`CompoundStroke.group_members`) -- so a hidden compound never shows its cut line stroked.
## Layer opacity is not applied: a thumbnail shows the shape, not how its layer composites it.
##
## Held in `Cache`, because the panel re-fills every row on every document change -- re-sampling and
## re-triangulating every shape per edit is exactly the per-refresh cost CLAUDE.md "Face polygons are
## tessellated ... once" rules out.


## `{"art", "bbox", "lum", "area"}` for the unit made of `ordered` -- its members back to front
## (`paint_order`). The unit's Border (`border_of`) is a member that paints behind the shape; it is its own
## ordinary face, so the compound's shared stroke is grouped over the OTHER members only -- a Border with
## the same stroke as its parent must not fuse into the compound's one band.
static func build(doc: AssetDocument, ordered: Array[int]) -> Dictionary:
	var art := FlatArt.new()
	var body: Array[int] = []
	for fid in ordered:
		var f := doc.faces.get_face(fid)
		if f != null and f.border_of == -1:
			body.append(fid)
	var stroke_plan := CompoundStroke.group_members(doc, body, true)
	for fid in ordered:
		art.push_face(doc, fid, 1.0, stroke_plan)
	return _result(art)


## `build`'s Line twin: the Line's stroke band.
static func build_line(doc: AssetDocument, line_id: int) -> Dictionary:
	var art := FlatArt.new()
	art.push_line(doc, line_id, 1.0)
	return _result(art)


static func _result(art: FlatArt) -> Dictionary:
	var cov := art.coverage()
	return {"art": art, "bbox": art.bounds(), "lum": cov["lum"], "area": cov["area"]}


## `member_ids` sorted into their layer's paint order (back to front). A lone face skips the lookup;
## `ranks` is a caller-kept `{}` memo of each layer's face -> paint position, filled on first use, so
## one refresh pass reads each layer's order once however many compounds it holds.
static func paint_order(doc: AssetDocument, member_ids: Array[int], ranks: Dictionary) -> Array[int]:
	var out: Array[int] = member_ids.duplicate()
	if out.size() < 2:
		return out
	var f := doc.faces.get_face(out[0])
	if f == null:
		return out
	if not ranks.has(f.layer):
		var rank: Dictionary[int, int] = {}
		var ids := doc.faces.ids_in_layer(f.layer)
		for i in ids.size():
			rank[ids[i]] = i
		ranks[f.layer] = rank
	var layer_rank: Dictionary = ranks[f.layer]
	out.sort_custom(func(a: int, b: int) -> bool: return int(layer_rank.get(a, 0)) < int(layer_rank.get(b, 0)))
	return out


## Exact (unhashed) fingerprint of everything `build` reads for the unit, `ordered` back to front: the
## curved-faces flag, then per member in paint order (so a reorder counts) its id, the shared path
## fingerprint (`FaceSignature` -- the canvas's own key) and its paint (fill or gradient stops, stroke
## colour/width/align/join). Name and `hidden` are not art and stay out.
static func signature(doc: AssetDocument, ordered: Array[int]) -> PackedFloat32Array:
	var curved := doc.curved_faces
	var sig := PackedFloat32Array([1.0 if curved else 0.0])
	for fid in ordered:
		var f := doc.faces.get_face(fid)
		sig.append(float(fid))
		if f == null:
			sig.append(-1.0)
			continue
		sig.append(float(f.loop.size()))
		var w := sig.size()
		sig.resize(w + FaceSignature.slots(f))
		sig.resize(FaceSignature.write(doc, f, curved, sig, w))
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


## `signature`'s Line twin: curved flag, the open-path fingerprint (`FaceSignature.write_line`), the
## stroke (width, colour, join, cap).
static func line_signature(doc: AssetDocument, line_id: int) -> PackedFloat32Array:
	var l := doc.lines.get_line(line_id)
	if l == null:
		return PackedFloat32Array([-1.0])
	var curved := doc.curved_faces
	var sig := PackedFloat32Array([1.0 if curved else 0.0, float(l.chain.size())])
	var w := sig.size()
	sig.resize(w + FaceSignature.path_slots(l.chain.size()))
	sig.resize(FaceSignature.write_line(doc, l, curved, sig, w))
	sig.append(l.stroke_width)
	_append_color(sig, l.stroke_color)
	sig.append(float(l.stroke_join))
	sig.append(float(l.stroke_cap))
	return sig


static func _append_color(sig: PackedFloat32Array, c: Color) -> void:
	sig.append_array(PackedFloat32Array([c.r, c.g, c.b, c.a]))


## Per-document thumbnail cache: shape units keyed by seed face id, Lines by line id (separate tables --
## different id spaces). The cache forgets everything when handed a different document (ids restart
## from 1 in every AssetDocument, so a stale entry would show another asset's shape).
##
## Two steps, so the panel can build progressively (`ThumbnailScheduler`): `lookup` says whether an
## entry is FRESH (its signature still matches) without building, handing back the stale art to keep
## drawing meanwhile; `build` does the work and stores it. `fetch` is both at once.
##
## Passes: the panel opens every refresh with `begin_pass`. A VALIDATING pass (the shell's refresh --
## the document may have changed) fingerprints each unit it looks up. A TRUSTED pass (a panel-local
## rebuild -- a click, a chevron, a view switch -- which cannot change the document) returns every
## entry already validated since the last validating pass as fresh, skipping the fingerprint;
## anything older is still validated. Same two-level idea as `CanvasView._face_entry_trusted`.
class Cache extends RefCounted:
	var _entries: Dictionary[int, Dictionary] = {}  # seed id -> {"members", "sig", "epoch", "thumb"}
	var _line_entries: Dictionary[int, Dictionary] = {}  # line id -> {"sig", "epoch", "thumb"}
	var _doc_id := 0
	var _epoch := 0
	var builds := 0  # rebuild counter -- lets tests and benches see a hit from a miss
	var fingerprints := 0  # signature counter -- a trusted pass leaves it untouched

	## Opens one refresh pass. `validate` = the document may have changed since the last pass.
	func begin_pass(validate: bool) -> void:
		if validate:
			_epoch += 1

	## `{"thumb": Dictionary, "fresh": bool}` for the shape unit -- `thumb` is `{}` when there is none
	## yet, else the cached (possibly stale) art. Never builds. `pass_memo` is a `{}` the caller keeps
	## for one refresh pass (layer paint orders, see `paint_order`).
	func lookup(doc: AssetDocument, seed_id: int, member_ids: Array[int], pass_memo: Dictionary) -> Dictionary:
		_adopt(doc)
		var entry: Dictionary = _entries.get(seed_id, {})
		if entry.is_empty():
			return {"thumb": {}, "fresh": false}
		if int(entry["epoch"]) == _epoch and entry["members"] == member_ids:
			return {"thumb": entry["thumb"], "fresh": true}
		var sig := ShapeThumbnail.signature(doc, ShapeThumbnail.paint_order(doc, member_ids, pass_memo))
		fingerprints += 1
		if entry["sig"] == sig:
			entry["epoch"] = _epoch
			entry["members"] = member_ids.duplicate()
			return {"thumb": entry["thumb"], "fresh": true}
		return {"thumb": entry["thumb"], "fresh": false}

	## Builds and stores the shape unit's thumbnail, returning it.
	func build(doc: AssetDocument, seed_id: int, member_ids: Array[int], pass_memo: Dictionary) -> Dictionary:
		_adopt(doc)
		var ordered := ShapeThumbnail.paint_order(doc, member_ids, pass_memo)
		var sig := ShapeThumbnail.signature(doc, ordered)
		fingerprints += 1
		var thumb := ShapeThumbnail.build(doc, ordered)
		_entries[seed_id] = {"members": member_ids.duplicate(), "sig": sig, "epoch": _epoch, "thumb": thumb}
		builds += 1
		return thumb

	## `lookup`, then `build` when not fresh -- the synchronous path.
	func fetch(doc: AssetDocument, seed_id: int, member_ids: Array[int], pass_memo: Dictionary) -> Dictionary:
		var hit := lookup(doc, seed_id, member_ids, pass_memo)
		if bool(hit["fresh"]):
			return hit["thumb"]
		return build(doc, seed_id, member_ids, pass_memo)

	## `lookup`'s Line twin.
	func lookup_line(doc: AssetDocument, line_id: int) -> Dictionary:
		_adopt(doc)
		var entry: Dictionary = _line_entries.get(line_id, {})
		if entry.is_empty():
			return {"thumb": {}, "fresh": false}
		if int(entry["epoch"]) == _epoch:
			return {"thumb": entry["thumb"], "fresh": true}
		var sig := ShapeThumbnail.line_signature(doc, line_id)
		fingerprints += 1
		if entry["sig"] == sig:
			entry["epoch"] = _epoch
			return {"thumb": entry["thumb"], "fresh": true}
		return {"thumb": entry["thumb"], "fresh": false}

	## `build`'s Line twin.
	func build_line(doc: AssetDocument, line_id: int) -> Dictionary:
		_adopt(doc)
		var sig := ShapeThumbnail.line_signature(doc, line_id)
		fingerprints += 1
		var thumb := ShapeThumbnail.build_line(doc, line_id)
		_line_entries[line_id] = {"sig": sig, "epoch": _epoch, "thumb": thumb}
		builds += 1
		return thumb

	## The cached thumbnail of a shape unit / Line, fresh or not -- `{}` when none.
	func cached(seed_id: int) -> Dictionary:
		return (_entries.get(seed_id, {}) as Dictionary).get("thumb", {})

	func cached_line(line_id: int) -> Dictionary:
		return (_line_entries.get(line_id, {}) as Dictionary).get("thumb", {})

	## Drops entries whose seed face / Line is gone -- skipped while the counts cannot exceed the store's.
	func prune(doc: AssetDocument) -> void:
		if _entries.size() > doc.faces.size():
			for seed_id: int in _entries.keys():
				if doc.faces.get_face(seed_id) == null:
					_entries.erase(seed_id)
		if _line_entries.size() > doc.lines.count():
			for line_id: int in _line_entries.keys():
				if doc.lines.get_line(line_id) == null:
					_line_entries.erase(line_id)

	## Forgets every entry -- the panel adopting a different asset (LayersPanel.set_asset_key).
	func clear() -> void:
		_entries.clear()
		_line_entries.clear()
		_doc_id = 0

	func size() -> int:
		return _entries.size() + _line_entries.size()

	func _adopt(doc: AssetDocument) -> void:
		if doc.get_instance_id() != _doc_id:
			_entries.clear()
			_line_entries.clear()
			_doc_id = doc.get_instance_id()
