class_name FaceHoles
extends RefCounted
## Make Hole / Release Hole on a GRID document (.claude/docs/HOLES.md "Make / Release"). Pure ops, UI-free.
##
## MAKE: each picked shape becomes a hole of the shape directly beneath it in paint order that fully encloses
## it (`encloser`) -- the inner face is removed and its loop becomes one more ring of the encloser, reusing the
## inner's vertices and edges exactly. RELEASE is the inverse: a hole ring becomes a face again, right above its
## former encloser. One pure `plan_make` drives the toolbar gate AND the commit, all-or-nothing, so they cannot
## drift (CLAUDE.md "One pure plan()"); a refused call mutates nothing.


## `{"pairs": Array[{"inner": int, "encloser": int}], "refusal": String}` for making each of `fids` a hole.
## `refusal` is "" when every pick has a legal encloser, else the first reason (and `pairs` is empty).
static func plan_make(doc: AssetDocument, fids: Array[int]) -> Dictionary:
	var out := {"pairs": [] as Array[Dictionary], "refusal": ""}
	var picks: Array[int] = []
	for fid in fids:
		if not picks.has(fid):
			picks.append(fid)
	if doc == null or doc.is_svg() or picks.is_empty():
		out["refusal"] = "Select the shape to cut as a hole"
		return out
	var parts := TopologyOps.parts_by_primary(doc)
	var pairs: Array[Dictionary] = []
	for fid in picks:
		var why := inner_refusal(doc, fid, parts)
		if why == "":
			var found := encloser(doc, fid, parts)
			why = String(found["refusal"])
			if why == "":
				pairs.append({"inner": fid, "encloser": int(found["face"])})
		if why != "":
			out["refusal"] = "%s %s" % [_label(doc, fid), why]
			return out
	for p in pairs:
		if picks.has(int(p["encloser"])):
			out["refusal"] = "%s is itself being made a hole" % _label(doc, int(p["encloser"]))
			return out
	var polys: Dictionary[int, PackedVector2Array] = {}
	for p in pairs:
		polys[int(p["inner"])] = FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(int(p["inner"])))
	for i in pairs.size():
		for j in range(i + 1, pairs.size()):
			if int(pairs[i]["encloser"]) != int(pairs[j]["encloser"]):
				continue
			var a := int(pairs[i]["inner"])
			var b := int(pairs[j]["inner"])
			if HoleFit.overlap_area(polys[a], polys[b]) > HoleFit.AREA_EPS:
				out["refusal"] = "%s and %s overlap" % [_label(doc, a), _label(doc, b)]
				return out
	out["pairs"] = pairs
	return out


## Why `fid` cannot be cut out as a hole by itself ("" when it can).
static func inner_refusal(doc: AssetDocument, fid: int, parts: Dictionary) -> String:
	var why := TopologyOps.plain_shape_refusal(doc, fid, parts)
	if why != "":
		return why
	why = TopologyOps.holed_refusal(doc, fid)
	if why != "":
		return why
	var f := doc.faces.get_face(fid)
	if f.hidden:
		return "is hidden"
	for ring in f.rings():
		for vid in ring:
			for other in doc.faces.using_vertex(int(vid)):
				if other != fid:
					return "shares corners with %s" % _label(doc, other)
	return ""


## `{"face": int, "refusal": String}`: the shape directly beneath `fid` (topmost first) that fully encloses it.
## A shape beneath that only partly covers it is skipped; one that overlaps a hole of it or runs along its rim
## stops the search with that reason (a hole cannot go there); nothing found is a refusal too.
static func encloser(doc: AssetDocument, fid: int, parts: Dictionary) -> Dictionary:
	var f := doc.faces.get_face(fid)
	var inner := FaceBoundarySampler.face_polygon(doc, f)
	var box := RegionBool.bbox(inner)
	var rank := TopologyOps.paint_rank(doc, fid)
	var below: Array[int] = []
	for id in doc.faces.ids():
		if id == fid or not TopologyOps.face_visible(doc, id):
			continue
		var c := doc.faces.get_face(id)
		if c.part_of != -1 or c.loop.size() < 3:
			continue
		var r := TopologyOps.paint_rank(doc, id)
		if r.x < rank.x or (r.x == rank.x and r.y < rank.y):
			below.append(id)
	below.sort_custom(func(a: int, b: int) -> bool:
		var ra := TopologyOps.paint_rank(doc, a)
		var rb := TopologyOps.paint_rank(doc, b)
		return ra.x > rb.x or (ra.x == rb.x and ra.y > rb.y))
	for id in below:
		var c := doc.faces.get_face(id)
		var outer := FaceBoundarySampler.face_polygon(doc, c)
		if not RegionBool.bbox(outer).grow(HoleFit.AREA_EPS).encloses(box):
			continue
		var region := RegionBool.make(outer, FaceBoundarySampler.hole_polygons(doc, c))
		match HoleFit.classify(inner, region):
			HoleFit.Fit.ENCLOSED:
				var why := TopologyOps.plain_shape_refusal(doc, id, parts)
				if why != "":
					return {"face": -1, "refusal": "cannot become a hole of %s (it %s)" % [_label(doc, id), why]}
				return {"face": id, "refusal": ""}
			HoleFit.Fit.OVERLAPS_HOLE:
				return {"face": -1, "refusal": "overlaps a hole of %s" % _label(doc, id)}
			HoleFit.Fit.TOUCHES:
				return {"face": -1, "refusal": "runs along the edge of %s" % _label(doc, id)}
	return {"face": -1, "refusal": "has no shape beneath it that fully encloses it"}


## Applies `plan_make`'s pairs. Returns the ENCLOSER ids (the shapes that grew a hole). Call only with a plan
## whose `refusal` is "".
static func make(doc: AssetDocument, pairs: Array[Dictionary]) -> Array[int]:
	var out: Array[int] = []
	for p in pairs:
		var inner := doc.faces.get_face(int(p["inner"]))
		var enc_id := int(p["encloser"])
		var enc := doc.faces.get_face(enc_id)
		TopologyOps.move_loop_edges_to_layer(doc, inner.loop, enc.layer)
		var holes: Array[PackedInt32Array] = enc.holes.duplicate()
		holes.append(inner.loop.duplicate())
		doc.faces.remove(int(p["inner"]))
		doc.faces.set_holes(enc_id, holes)
		if not out.has(enc_id):
			out.append(enc_id)
	return out


## The holes a selection touches, as `{"face": id, "hole": index}` (face ascending, hole ascending): every hole
## of a selected face (Face / Shape / Layer pick), the hole ring a selected vertex or edge sits on.
static func touched_holes(doc: AssetDocument, selection: SelectionModel) -> Array[Dictionary]:
	var seen: Dictionary[Vector2i, bool] = {}
	for fid in selection.of_kind(SelectionModel.Kind.FACE):
		var f := doc.faces.get_face(fid)
		if f == null:
			continue
		for k in f.holes.size():
			seen[Vector2i(fid, k)] = true
	for vid in selection.of_kind(SelectionModel.Kind.VERTEX):
		for fid in doc.faces.using_vertex(vid):
			var f := doc.faces.get_face(fid)
			for k in f.holes.size():
				if f.holes[k].has(vid):
					seen[Vector2i(fid, k)] = true
	for eid in selection.of_kind(SelectionModel.Kind.EDGE):
		var e := doc.edges.get_edge(eid)
		if e == null:
			continue
		for fid in doc.faces.using_vertex(e.a):
			var f := doc.faces.get_face(fid)
			for k in f.holes.size():
				if _ring_walks(f.holes[k], e.a, e.b):
					seen[Vector2i(fid, k)] = true
	var keys: Array[Vector2i] = []
	for key in seen:
		keys.append(key)
	keys.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.x < b.x or (a.x == b.x and a.y < b.y))
	var out: Array[Dictionary] = []
	for key in keys:
		out.append({"face": key.x, "hole": key.y})
	return out


## "" when every touched hole can be released, else why not. An empty list is its own refusal.
static func release_refusal(doc: AssetDocument, touched: Array[Dictionary]) -> String:
	if touched.is_empty():
		return "Select a shape with holes (or a vertex or edge on one)"
	var parts := TopologyOps.parts_by_primary(doc)
	for t in touched:
		var why := TopologyOps.plain_shape_refusal(doc, int(t["face"]), parts)
		if why != "":
			return "%s %s" % [_label(doc, int(t["face"])), why]
	return ""


## Releases `touched` (see `touched_holes`): each hole ring becomes a face again on its encloser's layer, painted
## like it and placed right above it. Returns the new face ids. Call only after `release_refusal` is "".
static func release(doc: AssetDocument, touched: Array[Dictionary]) -> Array[int]:
	var by_face: Dictionary[int, Array] = {}
	for t in touched:
		if not by_face.has(int(t["face"])):
			by_face[int(t["face"])] = []
		(by_face[int(t["face"])] as Array).append(int(t["hole"]))
	var out: Array[int] = []
	for fid in by_face:
		var enc := doc.faces.get_face(fid)
		var picked: Array = by_face[fid]
		var remaining: Array[PackedInt32Array] = []
		for k in enc.holes.size():
			if not picked.has(k):
				remaining.append(enc.holes[k])
		var anchor := fid
		for k in picked:
			var ring := _oriented_like(doc, enc.holes[int(k)], enc.loop)
			var nfid := doc.faces.add(ring, enc.layer, enc.fill)
			var nf := doc.faces.get_face(nfid)
			if enc.gradient != null:
				doc.faces.set_gradient(nfid, enc.gradient.clone())
			nf.pattern_recipe = enc.pattern_recipe
			nf.tint_target = enc.tint_target
			nf.layer_outline_excluded = enc.layer_outline_excluded
			var base := "%s hole" % enc.name if enc.name != "" else "hole"
			doc.faces.set_name(nfid, TopologyOps.dedupe_shape_sibling_name(doc, enc.layer, nfid, base))
			doc.faces.place_above(nfid, anchor)
			anchor = nfid
			out.append(nfid)
		doc.faces.set_holes(fid, remaining)
	return out


## `ring` reversed when its winding is opposite to `ref`'s (grid shapes are authored with one winding).
static func _oriented_like(doc: AssetDocument, ring: PackedInt32Array, ref: PackedInt32Array) -> PackedInt32Array:
	var same := signf(TopologyOps.signed_area(_positions(doc, ring))) == signf(TopologyOps.signed_area(_positions(doc, ref)))
	var out := ring.duplicate()
	if not same:
		out.reverse()
	return out


static func _positions(doc: AssetDocument, ring: PackedInt32Array) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for vid in ring:
		pts.append(Vector2(doc.vertices.get_pos(int(vid))))
	return pts


static func _ring_walks(ring: PackedInt32Array, a: int, b: int) -> bool:
	var n := ring.size()
	for i in n:
		var p := int(ring[i])
		var q := int(ring[(i + 1) % n])
		if (p == a and q == b) or (p == b and q == a):
			return true
	return false


static func _label(doc: AssetDocument, fid: int) -> String:
	var f := doc.faces.get_face(fid)
	if f != null and f.name != "":
		return "'%s'" % f.name
	return "Shape %d" % fid
