class_name ShapeThumbnail
extends RefCounted
## One shape unit's art for the Layers panel's grid view (`ShapeTile`): the unit's member faces (a
## compound's primary and parts, or a lone Border) as `FlatArt` -- fill then stroke band, the fill
## chain Fit Canvas's ghost and the canvas share -- plus its bounding box, so the tile can fit ANY
## shape to one uniform square (big shapes scale down, small ones up). Pure: document in, art out.
##
## A thumbnail shows the shape as it looks VISIBLE: `hidden` never changes the art (the tile dims a
## hidden shape itself), and a compound's shared stroke is grouped over every member, hidden ones
## included (`CompoundStroke.group_members`) -- so a hidden compound never shows its cut line stroked.
## Layer opacity is not applied: a thumbnail shows the shape, not how its layer composites it.
##
## Built through `Cache`, because the panel rebuilds every row on every document change --
## re-sampling and re-triangulating every shape per edit is exactly the per-refresh cost CLAUDE.md
## "Face polygons are tessellated ... once" rules out.


## `{"art": FlatArt, "bbox": Rect2}` for the unit made of `ordered` -- its members back to front
## (`paint_order`).
static func build(doc: AssetDocument, ordered: Array[int]) -> Dictionary:
	var art := FlatArt.new()
	var stroke_plan := CompoundStroke.group_members(doc, ordered, true)
	for fid in ordered:
		art.push_face(doc, fid, 1.0, stroke_plan)
	return {"art": art, "bbox": art.bounds()}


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
## curved-faces flag, then per member in paint order (so a reorder counts) its id, the shared geometry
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


static func _append_color(sig: PackedFloat32Array, c: Color) -> void:
	sig.append_array(PackedFloat32Array([c.r, c.g, c.b, c.a]))


## Per-document thumbnail cache, keyed by the unit's seed face id. A unit is rebuilt only when its
## `signature` changed; the cache forgets everything when handed a different document (face ids
## restart from 1 in every AssetDocument, so a stale entry would show another asset's shape).
##
## Passes: the panel opens every refresh with `begin_pass`. A VALIDATING pass (the shell's refresh --
## the document may have changed) fingerprints each unit it fetches. A TRUSTED pass (a panel-local
## rebuild -- a click, a chevron, a view switch -- which cannot change the document) returns every
## entry already validated since the last validating pass as-is, skipping the fingerprint; anything
## older is still validated. Same two-level idea as `CanvasView._face_entry_trusted`.
class Cache extends RefCounted:
	var _entries: Dictionary[int, Dictionary] = {}  # seed id -> {"members", "sig", "epoch", "thumb"}
	var _doc_id := 0
	var _epoch := 0
	var builds := 0  # rebuild counter -- lets tests and benches see a hit from a miss
	var fingerprints := 0  # signature counter -- a trusted pass leaves it untouched

	## Opens one refresh pass. `validate` = the document may have changed since the last pass.
	func begin_pass(validate: bool) -> void:
		if validate:
			_epoch += 1

	## The unit's `build` result, from cache when nothing it reads changed. `pass_memo` is a `{}` the
	## caller keeps for one refresh pass (layer paint orders, see `paint_order`).
	func fetch(doc: AssetDocument, seed_id: int, member_ids: Array[int], pass_memo: Dictionary) -> Dictionary:
		if doc.get_instance_id() != _doc_id:
			_entries.clear()
			_doc_id = doc.get_instance_id()
		var entry: Dictionary = _entries.get(seed_id, {})
		if not entry.is_empty() and int(entry["epoch"]) == _epoch and entry["members"] == member_ids:
			return entry["thumb"]
		var ordered := ShapeThumbnail.paint_order(doc, member_ids, pass_memo)
		var sig := ShapeThumbnail.signature(doc, ordered)
		fingerprints += 1
		if not entry.is_empty() and entry["sig"] == sig:
			entry["epoch"] = _epoch
			entry["members"] = member_ids.duplicate()
			return entry["thumb"]
		var thumb := ShapeThumbnail.build(doc, ordered)
		_entries[seed_id] = {"members": member_ids.duplicate(), "sig": sig, "epoch": _epoch, "thumb": thumb}
		builds += 1
		return thumb

	## Drops entries whose seed face is gone -- skipped while the count cannot exceed the store's.
	func prune(doc: AssetDocument) -> void:
		if _entries.size() <= doc.faces.size():
			return
		for seed_id: int in _entries.keys():
			if doc.faces.get_face(seed_id) == null:
				_entries.erase(seed_id)

	## Forgets every entry -- the panel adopting a different asset (LayersPanel.set_asset_key).
	func clear() -> void:
		_entries.clear()
		_doc_id = 0

	func size() -> int:
		return _entries.size()
