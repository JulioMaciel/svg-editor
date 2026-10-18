class_name HullOps
extends RefCounted
## Hull: one new shape from the convex hull of a target shape and the others picked with it. The refusal predicate
## (toolbar enablement and the op share it), the candidate filter and the hull itself. Pure statics over a document.
## .claude/docs/TOPOLOGY_OPS.md

## The subset of `face_ids` (order preserved) eligible for `hull_faces`: each id must exist, have a
## real loop (>= 3 vertices), and not be a Shape Component master/instance -- the
## same refusal set `VertexEdgeOps.split_candidate_face` uses (a Component instance is rewritten from its master
## every tick, so hulling any of them into a
## brand-new face would immediately desync). A compound member is fine: `hull_faces` deletes per
## outline (`CompoundOps.delete_parts`), so its unselected siblings stay. Returns an EMPTY array (never a
## 1-element one) when fewer than 2 candidates survive -- Hull needs at least 2 outlines to mean
## anything. Shared by `hull_refusal` (the panel's report) and `hull_faces` itself, so Apply can never
## run on a set the panel refused.
static func hull_candidate_faces(doc: AssetDocument, face_ids: Array[int]) -> Array[int]:
	var out: Array[int] = []
	for fid in face_ids:
		var f := doc.faces.get_face(fid)
		if f != null and _hull_eligible(f):
			out.append(fid)
	if out.size() < 2:
		return []
	return out


## One face's share of hull_candidate_faces: a real loop, not a Component master/instance.
static func _hull_eligible(f: FaceData) -> bool:
	return f.loop.size() >= 3 and not f.component_master and f.instance_of == -1


## For one hull side (`pa` -> `pb`, adjacent hull corners), the original candidate-face vertex ids
## it retraces, as `{"a": vid, "b": vid}` in `pa` -> `pb` order, or `{}` if no candidate face has an
## edge between exactly those two positions. Positions are bit-exact copies straight out of
## `VertexStore.get_pos` (same assumption `VertexStore.find_at` already makes), so plain `==` is
## safe. `records` holds one entry per loop vertex of every candidate: `{"fid","vid","pos","idx","n"}`.
static func _hull_side_source(records: Array, pa: Vector2, pb: Vector2) -> Dictionary:
	for ra in records:
		if (ra["pos"] as Vector2) != pa:
			continue
		for rb in records:
			if ra["fid"] != rb["fid"] or (rb["pos"] as Vector2) != pb:
				continue
			var n: int = ra["n"]
			var ia: int = ra["idx"]
			var ib: int = rb["idx"]
			if (ia + 1) % n == ib or (ib + 1) % n == ia:
				return {"a": ra["vid"], "b": rb["vid"]}
	return {}


## True when edge `e` (between world positions `pa`/`pb`) bulges to the OUTSIDE of the closed
## `hull_poly` -- the test `hull_faces` uses to decide whether a candidate's own curve gets copied
## onto the matching hull side (an inward bow would carve a bite out of what's supposed to stay
## convex). A single midpoint probe is enough here -- with 3+ hull corners and at most one bow per
## side, no adaptive step count is needed, unlike the draw path's `ViewCurveSampler.steps`.
static func _hull_edge_bows_outward(e: EdgeData, pa: Vector2, pb: Vector2, hull_poly: PackedVector2Array) -> bool:
	var mid := e.sample(pa, pb, 2)[1]
	return not Geometry2D.is_point_in_polygon(mid, hull_poly)


## `target` first, then `others` without it again -- every shape a hull wraps, each once.
static func _hull_members(target: int, others: Array[int]) -> Array[int]:
	var out: Array[int] = [target]
	for fid in others:
		if fid != target and not out.has(fid):
			out.append(fid)
	return out


## The convex hull of every corner of `candidates` in this repo's CW winding, or an empty polygon when it
## degenerates below 3 points (every corner on one line).
static func _hull_polygon(doc: AssetDocument, candidates: Array[int]) -> PackedVector2Array:
	var points := PackedVector2Array()
	for fid in candidates:
		for vid in doc.faces.get_face(fid).loop:
			points.append(Vector2(doc.vertices.get_pos(int(vid))))
	var hull := Geometry2D.convex_hull(points)
	if hull.size() > 1 and hull[0] == hull[hull.size() - 1]:
		hull.remove_at(hull.size() - 1)
	if hull.size() < 3:
		return PackedVector2Array()
	if PolyMath.signed_area(hull) < 0.0:
		hull.reverse()
	return hull


## "" when Hull can run around `target` over `others`, else a short reason the PANEL shows verbatim. THE
## shared predicate: `hull_faces` re-checks it, so Apply can never run on a set the panel refused. The
## target is the shape whose paint the hull takes and it is wrapped like the others, so it must itself be
## hullable (`hull_candidate_faces`' refusal set); an ineligible OTHER is skipped, as it always was. A hull
## whose corners all lie in one line is refused up front instead of failing silently at Apply.
static func hull_refusal(doc: AssetDocument, target: int, others: Array[int]) -> String:
	if doc == null or doc.is_svg():
		return "grid assets only"
	var f := doc.faces.get_face(target)
	if f == null:
		return "the target no longer exists"
	if not _hull_eligible(f):
		return "f%d can't be hulled (a Component)" % target
	var candidates := hull_candidate_faces(doc, _hull_members(target, others))
	if candidates.is_empty():
		return "nothing else to wrap (the other shapes are Components)"
	if _hull_polygon(doc, candidates).is_empty():
		return "the corners all lie in a line"
	return ""


## Wraps `target` and `others` in ONE new face whose boundary is their convex hull -- Hull's op. The hull
## takes the TARGET's paint (fill, gradient cloned, outline), picked on the canvas (TARGET_PICK.md): it
## replaces the old implicit donors (the last candidate in `doc.faces.ids()`, an insertion-order trap, and
## in keep mode the backmost). Re-validates through `hull_refusal` rather than trusting the caller (same
## rule `VertexEdgeOps.split_face` follows for `VertexEdgeOps.split_candidate_face`); returns -1 and mutates nothing on a refusal. The
## new face mints entirely FRESH vertices for its own loop -- never reuses one of the doomed originals' ids,
## same reasoning `VertexEdgeOps.split_face` always mints fresh vertices rather than share a coincident one.
## Layer and z-slot: the target's own (the hull takes its place). Deliberately NOT inherited: name/side/
## side_v/side_r/use_parent_name -- collapsing several shapes' worth of tags onto one new face has no single
## right answer, and copying the target's would collide under the parent-name pattern the moment a sibling
## shares its layer (see CLAUDE.md "Parent-name pattern"). A hull side that exactly retraces one candidate's
## own boundary edge (both endpoints survive as adjacent hull corners) copies that edge's curve across via
## `TopologyOps.copy_edge_curve` -- but ONLY when it bows OUTWARD (`_hull_edge_bows_outward`), so two circles hull into a
## true round-ended capsule while an inward bow between two hull corners is deliberately clipped to a
## straight chord. Every candidate is then removed via `CompoundOps.delete_parts` (`TopologyDelete.delete_shape` per outline: its own
## now-orphaned edges/vertices ride along for free, and a compound member takes only itself --
## its unselected siblings stay one compound) -- run AFTER the new face and edges are minted, so nothing
## here ever reads a half-deleted candidate.
##
## `delete_originals` false is Hull's keep mode (the toolbar's sticky right-click / the panel's checkbox,
## .claude/docs/TOPOLOGY_OPS.md "Hull"): the candidates all stay, and the hull becomes a BACKDROP -- it
## takes the layer and slot of the BACKMOST candidate (true paint order, `TopologyOps.paint_rank`) and sits directly
## behind it, so every original still shows on top and only the gaps between them fill. Only the PAINT comes
## from the target: its own slot could bury every original behind the hull.
static func hull_faces(doc: AssetDocument, target: int, others: Array[int], delete_originals: bool = true) -> int:
	if not hull_refusal(doc, target, others).is_empty():
		return -1
	var candidates := hull_candidate_faces(doc, _hull_members(target, others))
	var hull := _hull_polygon(doc, candidates)
	var records: Array[Dictionary] = []
	for fid in candidates:
		var f := doc.faces.get_face(fid)
		var n := f.loop.size()
		for idx in n:
			var vid := int(f.loop[idx])
			records.append({"fid": fid, "vid": vid, "pos": Vector2(doc.vertices.get_pos(vid)), "idx": idx, "n": n})
	# The slot reference: the target's own place (delete mode), or the backmost candidate's (keep mode).
	var slot_fid := target
	if not delete_originals:
		for fid in candidates:
			if TopologyOps.paint_rank(doc, fid) < TopologyOps.paint_rank(doc, slot_fid):
				slot_fid = fid
	var layer := doc.faces.get_face(slot_fid).layer
	var donor := doc.faces.get_face(target)
	var fill := donor.fill
	var gradient: FaceGradient = donor.gradient
	var outline_width := donor.outline_width
	var outline_color := donor.outline_color
	var outline_align := donor.outline_align
	var outline_join := donor.outline_join
	var hull_verts := PackedInt32Array()
	for p in hull:
		hull_verts.append(doc.vertices.add(p))
	var hn := hull_verts.size()
	for i in hn:
		var va := int(hull_verts[i])
		var vb := int(hull_verts[(i + 1) % hn])
		doc.edges.add(va, vb, layer)
		var src := _hull_side_source(records, hull[i], hull[(i + 1) % hn])
		if src.is_empty():
			continue
		var sa: int = src["a"]
		var sb: int = src["b"]
		var seid := doc.edges.find_between(sa, sb)
		if seid == -1:
			continue
		var se := doc.edges.get_edge(seid)
		if se.is_curved() and _hull_edge_bows_outward(se, doc.vertices.get_pos(sa), doc.vertices.get_pos(sb), hull):
			TopologyOps.copy_edge_curve(doc, sa, sb, va, vb)
	var nfid := doc.faces.add(hull_verts, layer, fill)
	if gradient != null:
		doc.faces.set_gradient(nfid, gradient.clone())
	if outline_width > 0.0:
		doc.faces.set_outline(nfid, outline_width, outline_color, outline_align, outline_join)
	doc.faces.place_behind(nfid, slot_fid)
	# Per outline: a compound member leaves its unselected siblings standing as their own compound.
	if delete_originals:
		CompoundOps.delete_parts(doc, candidates)
	return nfid
