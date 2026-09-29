class_name CompoundMerge
extends RefCounted
## Re-merges the pieces of a compound shape wherever two of them no longer need their seam: pieces that
## meet along ONE contiguous run of twin sides, whose union is therefore a single hole-free ring --
## .claude/docs/COMPOUND_SHAPES.md "Re-merging after a cut". The pieces of a split region exist only
## because the grid model has no holes (`RegionBool.split_holes`, which already merges back what it can
## within one split). A later cut can open the hole a seam was protecting -- Subtract Z trims every piece
## of a compound as its own target, each split and re-merged alone, so a seam between two pieces, or
## between a trimmed piece and an untouched one, survived with nothing left to protect (9 of 59 on a
## converted portrait, 2026-09-28). ShapeSubtract.apply runs `merge` on every compound it touched.
##
## The merge is IN PLACE, Simplify's own idiom: `keep` absorbs `gone`, keeping its face id, z-slot and
## identity; `gone`'s two sides adjoining the run are re-pointed at `keep`'s run-end vertices
## (`EdgeStore.set_endpoints`, same positions, so every handle offset stays valid) and everything along
## the run -- both sides' edges, `keep`'s run vertices, `gone`'s run vertices -- is deleted. No vertex
## moves and no curve is refit: the union draws exactly as the two pieces did. Pure: no UI, no history.

## Twin-side control points must agree this closely (cells) -- BoundaryStitch.MATCH_EPS' own scale.
const MATCH_EPS := 2e-5
## A face between the two pieces in paint order overlapping `gone` by more than this (cells²) would
## draw differently once `gone`'s area moves to `keep`'s z-slot: no merge.
const OVERLAP_EPS := 1e-6
## The merged ring's area must equal the two pieces' sum within this fraction -- a guard that the two
## really only share their seam.
const AREA_TOL := 1e-4


## Merges pieces of the compound whose primary is `primary` until no pair qualifies. Only a pair
## holding at least one `fresh` face (what the calling op just minted) is considered: two untouched
## pieces sharing one seam are a user's own Split of a compound piece (`split_face` keeps both halves
## in the compound), never undone behind their back. A survivor that absorbed a fresh face is fresh.
## Returns every face id merged away (never the primary: a pair holding it always keeps it).
static func merge(doc: AssetDocument, primary: int, fresh: Dictionary[int, bool]) -> Array[int]:
	var gone_ids: Array[int] = []
	if doc == null or not doc.faces.has(primary):
		return gone_ids
	var is_fresh := fresh.duplicate()
	var borders := TopologyOps.borders_by_parent(doc)
	var order := _paint_order(doc)
	while true:
		var members := TopologyOps.compound_faces(doc, primary)
		if members.size() < 2:
			break
		var merged := false
		for pair in _touching_pairs(doc, members):
			if not is_fresh.has(pair.x) and not is_fresh.has(pair.y):
				continue
			var keep := _keeper(doc, primary, pair.x, pair.y)
			var gone := pair.y if keep == pair.x else pair.x
			if _try_merge(doc, keep, gone, borders, order):
				gone_ids.append(gone)
				is_fresh[keep] = true
				merged = true
				break
		if not merged:
			break
	return gone_ids


## Every unordered pair of `members` with at least one side on the same two positions the other way
## round, in `members` order (the primary first) so the result is deterministic.
static func _touching_pairs(doc: AssetDocument, members: Array[int]) -> Array[Vector2i]:
	var owner: Dictionary[Vector4, int] = {}  # directed side ends -> member
	for fid in members:
		var f := doc.faces.get_face(fid)
		var n := f.loop.size()
		for i in n:
			owner[_key(doc.vertices.get_pos(int(f.loop[i])), doc.vertices.get_pos(int(f.loop[(i + 1) % n])))] = fid
	var seen: Dictionary[Vector2i, bool] = {}
	var out: Array[Vector2i] = []
	for fid in members:
		var f := doc.faces.get_face(fid)
		var n := f.loop.size()
		for i in n:
			var rev := _key(doc.vertices.get_pos(int(f.loop[(i + 1) % n])), doc.vertices.get_pos(int(f.loop[i])))
			if not owner.has(rev) or owner[rev] == fid:
				continue
			var other: int = owner[rev]
			var pair := Vector2i(mini(fid, other), maxi(fid, other))
			if not seen.has(pair):
				seen[pair] = true
				out.append(Vector2i(fid, other))
	return out


## Which of a pair survives: the primary when it is one of them (the row's identity lives there), else
## the larger piece -- `delete_outlines`' own promotion rule.
static func _keeper(doc: AssetDocument, primary: int, a: int, b: int) -> int:
	if a == primary or b == primary:
		return primary
	return a if _area(doc, a) >= _area(doc, b) else b


## Merges `gone` into `keep` when their union is one hole-free ring that draws exactly as the two did.
## Refuses, touching nothing, otherwise.
static func _try_merge(doc: AssetDocument, keep: int, gone: int, borders: Dictionary,
		order: Dictionary[int, int]) -> bool:
	var fk := doc.faces.get_face(keep)
	var fg := doc.faces.get_face(gone)
	if not _same_paint(fk, fg) or not _mergeable_face(doc, keep, borders) \
			or not _mergeable_face(doc, gone, borders):
		return false
	var a := fk.loop
	var b := fg.loop
	var n := a.size()
	var m := b.size()

	# Every side of `keep` with a twin on `gone`: same two positions the other way round, same curve.
	var b_side: Dictionary[Vector4, int] = {}
	for j in m:
		b_side[_key(_pos(doc, b[j]), _pos(doc, b[(j + 1) % m]))] = j
	var twin := PackedInt32Array()
	twin.resize(n)
	var shared := 0
	for i in n:
		twin[i] = -1
		var j: int = b_side.get(_key(_pos(doc, a[(i + 1) % n]), _pos(doc, a[i])), -1)
		if j != -1 and _same_curve_reversed(doc, a[i], a[(i + 1) % n], b[j], b[(j + 1) % m]):
			twin[i] = j
			shared += 1
	if shared == 0 or shared >= n or shared >= m:
		return false
	# ONE contiguous run, or the union would hold a hole between the runs.
	var s := -1
	var runs := 0
	for i in n:
		if twin[i] != -1 and twin[(i - 1 + n) % n] == -1:
			runs += 1
			s = i
	if runs != 1:
		return false
	var e := (s + shared - 1) % n
	for k in shared:  # `gone` walks the same run backwards, side for side
		if twin[(s + k) % n] != (twin[s] - k + m * shared) % m:
			return false

	var p_keep := int(a[s])
	var q_keep := int(a[(e + 1) % n])
	var p_gone_i := (twin[s] + 1) % m
	var q_gone_i := twin[e]
	var p_gone := int(b[p_gone_i])
	var q_gone := int(b[q_gone_i])

	# The merged loop: `keep` from Q round to P, then `gone` strictly between P and Q.
	var loop := PackedInt32Array()
	var i := (e + 1) % n
	while true:
		loop.append(int(a[i]))
		if i == s:
			break
		i = (i + 1) % n
	var interior := PackedInt32Array()
	var j := (p_gone_i + 1) % m
	while j != q_gone_i:
		interior.append(int(b[j]))
		j = (j + 1) % m
	loop.append_array(interior)
	if loop.size() < 3:
		return false

	# The two sides of `gone` adjoining the run, re-pointed from its run ends to `keep`'s.
	var rewire: Array[Dictionary] = []
	if interior.is_empty():
		rewire.append({"eid": doc.edges.find_between(p_gone, q_gone), "from": [p_gone, q_gone], "to": [p_keep, q_keep]})
	else:
		rewire.append({"eid": doc.edges.find_between(p_gone, interior[0]), "from": [p_gone], "to": [p_keep]})
		rewire.append({"eid": doc.edges.find_between(interior[interior.size() - 1], q_gone), "from": [q_gone], "to": [q_keep]})

	# Everything along the run goes: both sides' edges and every run vertex but `keep`'s two ends.
	var doomed_edges: Array[int] = []
	var doomed_verts: Array[int] = []
	for k in shared:
		var ia := (s + k) % n
		doomed_edges.append(doc.edges.find_between(int(a[ia]), int(a[(ia + 1) % n])))
		var jb := twin[ia]
		doomed_edges.append(doc.edges.find_between(int(b[jb]), int(b[(jb + 1) % m])))
		if k > 0:
			doomed_verts.append(int(a[ia]))
	j = q_gone_i
	while true:
		doomed_verts.append(int(b[j]))
		if j == p_gone_i:
			break
		j = (j + 1) % m
	if not _safe_to_rewrite(doc, keep, gone, doomed_edges, doomed_verts, rewire):
		return false
	if not _draws_the_same(doc, keep, gone, loop, rewire, order):
		return false

	for eid in doomed_edges:
		doc.edges.remove(eid)
	for r in rewire:
		var ed := doc.edges.get_edge(int(r["eid"]))
		var na := ed.a
		var nb := ed.b
		var from: Array = r["from"]
		var to: Array = r["to"]
		for k in from.size():
			if na == int(from[k]):
				na = int(to[k])
			if nb == int(from[k]):
				nb = int(to[k])
		doc.edges.set_endpoints(int(r["eid"]), na, nb)
	doc.faces.set_loop(keep, loop)
	doc.faces.remove(gone)
	for v in doomed_verts:
		if not doc.edges.touches_vertex(v) and not doc.faces.touches_vertex(v) and not doc.lines.touches_vertex(v):
			doc.vertices.remove(v)
	return true


## Nothing outside the two pieces rides on what the merge deletes or re-points: every edge exists and
## belongs to these two faces alone, every doomed vertex is used by its own piece only (no Line, no
## third edge, no per-vertex colour to lose), and no re-pointed side would duplicate an existing edge.
static func _safe_to_rewrite(doc: AssetDocument, keep: int, gone: int, doomed_edges: Array[int],
		doomed_verts: Array[int], rewire: Array[Dictionary]) -> bool:
	for eid in doomed_edges:
		if eid == -1:
			return false
	for r in rewire:
		if int(r["eid"]) == -1:
			return false
	for v in doomed_verts:
		if doc.vertices.has_color(v) or not doc.lines.using_vertex(v).is_empty():
			return false
		if doc.edges.using_vertex(v).size() > 2:
			return false
		for fid in doc.faces.using_vertex(v):
			if fid != keep and fid != gone:
				return false
	for r in rewire:
		for v: int in (r["from"] as Array):
			for fid in doc.faces.using_vertex(v):
				if fid != gone:
					return false
	# A re-pointed side must not land on a pair some edge already joins.
	for r in rewire:
		var ed := doc.edges.get_edge(int(r["eid"]))
		var na := ed.a
		var nb := ed.b
		var from: Array = r["from"]
		var to: Array = r["to"]
		for k in from.size():
			if na == int(from[k]):
				na = int(to[k])
			if nb == int(from[k]):
				nb = int(to[k])
		if doc.edges.find_between(na, nb) != -1:
			return false
	return true


## The merged ring is SIMPLE with no repeated position (a pinch is not one ring), covers exactly the two
## pieces' area, and no face drawn between the two pieces overlaps `gone` -- whose area now draws in
## `keep`'s z-slot.
static func _draws_the_same(doc: AssetDocument, keep: int, gone: int, loop: PackedInt32Array,
		rewire: Array[Dictionary], order: Dictionary[int, int]) -> bool:
	var seen: Dictionary[Vector2, bool] = {}
	for v in loop:
		var p := _pos(doc, v)
		if seen.has(p):
			return false
		seen[p] = true
	# Sampled through the controls of the edges the merged sides WILL be: `gone`'s re-pointed ones keep
	# their handles, and sit on the same positions.
	var alias: Dictionary[int, int] = {}
	for r in rewire:
		var from: Array = r["from"]
		var to: Array = r["to"]
		for k in from.size():
			alias[int(to[k])] = int(from[k])
	var sp := SvgSubpath.new()
	sp.closed = true
	var k := loop.size()
	var outs := PackedVector2Array()
	var ins := PackedVector2Array()
	outs.resize(k)
	ins.resize(k)
	for i in k:
		var va := int(loop[i])
		var vb := int(loop[(i + 1) % k])
		var pa := _pos(doc, va)
		var pb := _pos(doc, vb)
		var sa := va
		var sb := vb
		if doc.edges.find_between(va, vb) == -1:
			sa = int(alias.get(va, va))
			sb = int(alias.get(vb, vb))
		var c := ShapeSimplify.side_controls(doc, sa, sb, pa, pb)
		outs[i] = c[0] - pa
		ins[(i + 1) % k] = c[1] - pb
	for i in k:
		sp.add_anchor(_pos(doc, int(loop[i])), ins[i], outs[i])
	var ring := RingRefit.sample_ring(sp)
	if not RingRefit.is_simple_ring(ring):
		return false
	var want := _area(doc, keep) + _area(doc, gone)
	if absf(absf(TopologyOps.signed_area(ring)) - want) > AREA_TOL * maxf(1.0, want):
		return false
	var zk: int = order.get(keep, -1)
	var zg: int = order.get(gone, -1)
	var lo := mini(zk, zg)
	var hi := maxi(zk, zg)
	if lo == -1:
		return false
	var poly := FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(gone))
	var box := RegionBool.bbox(poly)
	for fid: int in order:
		var z: int = order[fid]
		if z <= lo or z >= hi or not TopologyOps.face_visible(doc, fid):
			continue
		var other := FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(fid))
		if not box.intersects(RegionBool.bbox(other)):
			continue
		var overlap := 0.0
		for piece in Geometry2D.intersect_polygons(poly, other):
			overlap += absf(TopologyOps.signed_area(piece))
		if overlap > OVERLAP_EPS:
			return false
	return true


## Same layer and exactly the same paint, so the union draws as the two pieces did.
static func _same_paint(a: FaceData, b: FaceData) -> bool:
	if a.layer != b.layer or a.fill != b.fill or a.hidden != b.hidden or a.pattern_recipe != b.pattern_recipe \
			or a.tint_target != b.tint_target:
		return false
	if a.stroke_width != b.stroke_width or (a.stroke_width > 0.0 and (a.stroke_color != b.stroke_color
			or a.stroke_align != b.stroke_align or a.stroke_join != b.stroke_join)):
		return false
	if (a.gradient == null) != (b.gradient == null):
		return false
	return a.gradient == null or a.gradient.to_json() == b.gradient.to_json()


## Not a Border, not a Border's parent (`resync_borders` tracks its loop index for index), not a Shape
## Component master or instance, not in a Component layer tree, not on a locked layer.
static func _mergeable_face(doc: AssetDocument, fid: int, borders: Dictionary) -> bool:
	var f := doc.faces.get_face(fid)
	if f.border_of != -1 or borders.has(fid) or f.component_master or f.instance_of != -1:
		return false
	return not doc.layers.is_locked(f.layer) and not ComponentOps.in_component_tree(doc, f.layer)


## True when the side `a0 -> a1` and the side `b0 -> b1` (its reverse, by position) are one curve.
static func _same_curve_reversed(doc: AssetDocument, a0: int, a1: int, b0: int, b1: int) -> bool:
	var ca := ShapeSimplify.side_controls(doc, a0, a1, _pos(doc, a0), _pos(doc, a1))
	var cb := ShapeSimplify.side_controls(doc, b0, b1, _pos(doc, b0), _pos(doc, b1))
	return ca[0].distance_to(cb[1]) <= MATCH_EPS and ca[1].distance_to(cb[0]) <= MATCH_EPS


## Face id -> its slot in TRUE paint order (layer by layer, then z-slot), back = 0.
static func _paint_order(doc: AssetDocument) -> Dictionary[int, int]:
	var out: Dictionary[int, int] = {}
	for lid in doc.layers.order():
		for fid in doc.faces.ids_in_layer(lid):
			out[fid] = out.size()
	return out


## `fid`'s area through its curves, sampled exactly as `_draws_the_same` samples the merged ring (the
## same sides sample to the same points), so the two compare to rounding.
static func _area(doc: AssetDocument, fid: int) -> float:
	var sp := ShapeSimplify.face_subpath(doc, doc.faces.get_face(fid))
	return 0.0 if sp == null else absf(TopologyOps.signed_area(RingRefit.sample_ring(sp)))


static func _pos(doc: AssetDocument, vid: int) -> Vector2:
	return doc.vertices.get_pos(vid)


## Side a -> b as a DIRECTED, exact key: a compound's pieces meet on the very same positions (each cut
## is minted once for both sides), and the direction is what tells a twin from a copy.
static func _key(a: Vector2, b: Vector2) -> Vector4:
	return Vector4(a.x, a.y, b.x, b.y)
