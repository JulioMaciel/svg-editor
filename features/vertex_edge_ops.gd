class_name VertexEdgeOps
extends RefCounted
## Vertex / edge surgery: insert a vertex on an edge, split an edge exactly, dissolve or merge vertices, and split a
## face along a diagonal (`split_candidate_face` is the shared legality predicate). Pure statics over a document.
## .claude/docs/TOPOLOGY_OPS.md

## Inserts a new vertex at `pos` onto edge `edge_id`: splits the edge (a,b) into (a,V) and (V,b),
## and inserts V between a and b in every face loop where they're adjacent (so the shape stays
## consistent). If the edge is curved, it's subdivided at the curve parameter nearest `pos` so
## both halves keep its bow (an approximation — `pos` itself stays the exact split point; only the
## two halves' control offsets come from the subdivision). `pos` is normally a whole-cell integer
## point, except in decimal-grid mode (see CanvasView/EditTool "Decimal (0.1) sub-grid"), where it
## can land on a 0.1-aligned fractional point instead. Returns the new vertex id, or -1 if the edge
## is gone. Headline op for click-edge-to-add.
static func insert_vertex_on_edge(doc: AssetDocument, edge_id: int, pos: Vector2) -> int:
	var e := doc.edges.get_edge(edge_id)
	if e == null:
		return -1
	var a := e.a
	var b := e.b
	# `pos` coinciding with an endpoint (e.g. a near-miss click that still rounds to that vertex's
	# own grid cell) must not spawn a coincident duplicate vertex — just hand back the existing one.
	if doc.vertices.get_pos(a) == pos:
		return a
	if doc.vertices.get_pos(b) == pos:
		return b
	var layer := e.layer
	var was_curved := e.is_curved()
	var halves: Dictionary = {}
	if was_curved:
		var pa := Vector2(doc.vertices.get_pos(a))
		var pb := Vector2(doc.vertices.get_pos(b))
		halves = e.subdivide(pa, pb, e.nearest_t(pa, pb, pos))
	var v := doc.vertices.add(pos)
	doc.edges.remove(edge_id)
	var e1 := doc.edges.add(a, v, layer)
	var e2 := doc.edges.add(v, b, layer)
	if was_curved:
		_apply_curve(doc.edges.get_edge(e1), halves["curve_a"])
		_apply_curve(doc.edges.get_edge(e2), halves["curve_b"])
	for fid in doc.faces.ids():
		_insert_into_loop(doc, fid, a, b, v)
	return v


## Splits the side va -> vb into `curves.size()` pieces meeting at `points` (walk order, one fewer
## than the pieces), each piece an absolute cubic [p0, c0, c1, p1] in walk direction -- the exact
## sub-curves `BoundaryStitch.Stitcher.side_split` hands back, so the split changes no geometry and a
## trimmed shape minted from the same pieces meets this one along the very same curve (see
## .claude/docs/SUBTRACT.md "Flush, exact seams"). A piece whose controls sit ON its ends is stored
## STRAIGHT, every other one CUBIC (a QUAD source comes back elevated, the same curve). The new
## vertices sit exactly at `points` and are threaded into every face loop and Line chain that walks
## va-vb, either way round.
## Returns the new vertex ids in walk order, or [] when nothing was split.
static func split_edge_exact(doc: AssetDocument, va: int, vb: int, points: PackedVector2Array,
		curves: Array[PackedVector2Array]) -> PackedInt32Array:
	var eid := doc.edges.find_between(va, vb)
	if eid == -1 or points.is_empty() or curves.size() != points.size() + 1:
		return PackedInt32Array()
	var old := doc.edges.get_edge(eid)
	var layer := old.layer
	var hidden := old.hidden
	var mids := PackedInt32Array()
	for p in points:
		mids.append(doc.vertices.add(p))
	var chain := PackedInt32Array([va])
	chain.append_array(mids)
	chain.append(vb)
	doc.edges.remove(eid)
	for i in curves.size():
		var ne := doc.edges.add(int(chain[i]), int(chain[i + 1]), layer)
		var e := doc.edges.get_edge(ne)
		e.hidden = hidden
		var c := curves[i]
		if c[1] == c[0] and c[2] == c[3]:
			continue
		var p0 := doc.vertices.get_pos(int(chain[i]))
		var p1 := doc.vertices.get_pos(int(chain[i + 1]))
		e.curve = EdgeData.CurveKind.CUBIC
		e.cp1 = c[1] - p0
		e.cp2 = c[2] - p1
	for fid in doc.faces.using_vertex(va):
		var f := doc.faces.get_face(fid)
		if f != null:
			var rings := f.rings()
			for k in rings.size():
				var spliced := _spliced(rings[k], va, vb, mids, true)
				if spliced.size() != rings[k].size():
					doc.faces.set_ring(fid, k, spliced)
	for lid in doc.lines.using_vertex(va):
		var l := doc.lines.get_line(lid)
		if l != null:
			var chain_l := _spliced(l.chain, va, vb, mids, false)
			if chain_l.size() != l.chain.size():
				doc.lines.set_chain(lid, chain_l)
	return mids


## `seq` with `mids` threaded between every adjacent va/vb pair (reversed where it walks vb -> va);
## `closed` also checks the wrap-around pair. Unchanged when va and vb are never adjacent.
static func _spliced(seq: PackedInt32Array, va: int, vb: int, mids: PackedInt32Array,
		closed: bool) -> PackedInt32Array:
	var n := seq.size()
	var out := PackedInt32Array()
	var back := mids.duplicate()
	back.reverse()
	for i in n:
		var p := int(seq[i])
		out.append(p)
		if not closed and i == n - 1:
			break
		var q := int(seq[(i + 1) % n])
		if p == va and q == vb:
			out.append_array(mids)
		elif p == vb and q == va:
			out.append_array(back)
	return out


## Copies a `subdivide()` half (`{"curve", "cp1", "cp2"}`) onto `e`.
static func _apply_curve(e: EdgeData, half: Dictionary) -> void:
	e.curve = int(half["curve"])
	e.cp1 = half["cp1"]
	e.cp2 = half["cp2"]


## Inserts `v` between `a` and `b` in `f`'s loop if they are adjacent (either direction). No-op otherwise.
static func _insert_into_loop(doc: AssetDocument, fid: int, a: int, b: int, v: int) -> void:
	var f := doc.faces.get_face(fid)
	if f == null:
		return
	var rings := f.rings()
	for r in rings.size():
		var loop := rings[r]
		var n := loop.size()
		for i in n:
			var p := int(loop[i])
			var q := int(loop[(i + 1) % n])
			if (p == a and q == b) or (p == b and q == a):
				var new_loop := PackedInt32Array()
				for k in n:
					new_loop.append(int(loop[k]))
					if k == i:
						new_loop.append(v)
				doc.faces.set_ring(fid, r, new_loop)
				break


## Removes a vertex while keeping the shape closed: if V has exactly 2 incident edges (a,V),(V,b),
## merge them into (a,b) and drop V from each face loop (deleting a face that would fall below 3
## vertices). Any other configuration falls back to the cascading delete_vertex.
static func dissolve_vertex(doc: AssetDocument, vid: int) -> void:
	var inc := doc.edges.using_vertex(vid)
	if inc.size() != 2:
		TopologyDelete.delete_vertex(doc, vid)
		return
	var e0 := doc.edges.get_edge(inc[0])
	var e1 := doc.edges.get_edge(inc[1])
	var a := e0.b if e0.a == vid else e0.a
	var b := e1.b if e1.a == vid else e1.a
	var layer := e0.layer
	doc.edges.remove(inc[0])
	doc.edges.remove(inc[1])
	if a != b and doc.edges.find_between(a, b) == -1:
		doc.edges.add(a, b, layer)
	for fid in doc.faces.using_vertex(vid):
		var f := doc.faces.get_face(fid)
		if f.loop.has(vid):
			var new_loop := _ring_without(f.loop, vid)
			if new_loop.size() < 3:
				doc.faces.remove(fid)
				continue
			doc.faces.set_loop(fid, new_loop)
		if not f.has_holes():
			continue
		var kept: Array[PackedInt32Array] = []
		for ring in f.holes:
			var hole := _ring_without(ring, vid) if ring.has(vid) else ring
			if hole.size() >= 3:
				kept.append(hole)
		doc.faces.set_holes(fid, kept)
	doc.vertices.remove(vid)


## `ring` without vertex `vid`.
static func _ring_without(ring: PackedInt32Array, vid: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for x in ring:
		if int(x) != vid:
			out.append(int(x))
	return out


## `ring` with every doomed vertex replaced by `survivor`, a consecutive duplicate (two merged corners that were
## adjacent) collapsed, and the wrap-around duplicate dropped.
static func _ring_merged(ring: PackedInt32Array, doomed: Dictionary, survivor: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for v in ring:
		var vv: int = survivor if doomed.has(int(v)) else int(v)
		if out.size() > 0 and out[out.size() - 1] == vv:
			continue
		out.append(vv)
	if out.size() > 1 and out[0] == out[out.size() - 1]:
		out.remove_at(out.size() - 1)
	return out


## Merges 2+ vertices into one, at their averaged position. Internal helper (`FitCanvas` collapses
## snap-coincident corners with it); the toolbar Merge button was retired, 2026-10-07. Every
## edge/face referencing a merged vertex is repointed to the survivor (`ids[0]`); an edge that
## collapses to a self-loop (both endpoints merged into the same survivor) is dropped, and a
## duplicate edge the merge creates between two already-connected vertices is deduped down to one
## (keeping whichever is found first). Face loops are rewritten in place, collapsing any resulting
## consecutive duplicate vertex (two merged corners that were adjacent in the same face) and
## dropping a face that falls below 3 distinct vertices — the same shape-preserving rules
## `dissolve_vertex` above already uses. Curve offsets need no adjustment: `cp1`/`cp2` are relative
## to their edge's own endpoints, so they stay visually consistent across the survivor's moved
## position exactly like an ordinary vertex drag. Returns the survivor's id, or -1 if fewer than 2
## distinct ids were passed.
static func merge_vertices(doc: AssetDocument, ids: Array[int]) -> int:
	var unique: Array[int] = []
	for id in ids:
		if not unique.has(id):
			unique.append(id)
	if unique.size() < 2:
		return -1
	var sum := Vector2.ZERO
	for id in unique:
		sum += doc.vertices.get_pos(id)
	var avg: Vector2 = sum / float(unique.size())
	var survivor: int = unique[0]
	var doomed: Dictionary[int, bool] = {}
	for i in range(1, unique.size()):
		doomed[unique[i]] = true

	var dead_edges: Array[int] = []
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		# set_endpoints, not a direct e.a/e.b write -- EdgeStore keeps an endpoint-pair index behind
		# find_between, and writing the fields directly would strand it (see EdgeStore._by_pair).
		if doomed.has(e.a) or doomed.has(e.b):
			doc.edges.set_endpoints(eid,
				survivor if doomed.has(e.a) else e.a,
				survivor if doomed.has(e.b) else e.b)
		if e.a == e.b:
			dead_edges.append(eid)
	for eid in dead_edges:
		doc.edges.remove(eid)
	var seen_pairs: Dictionary[String, bool] = {}
	var dup_edges: Array[int] = []
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		var key := "%d_%d" % [mini(e.a, e.b), maxi(e.a, e.b)]
		if seen_pairs.has(key):
			dup_edges.append(eid)
		else:
			seen_pairs[key] = true
	for eid in dup_edges:
		doc.edges.remove(eid)

	var dead_faces: Array[int] = []
	for fid in doc.faces.ids():
		var f := doc.faces.get_face(fid)
		var touched := false
		for ring in f.rings():
			for v in ring:
				if doomed.has(int(v)):
					touched = true
					break
			if touched:
				break
		if not touched:
			continue
		var new_loop := _ring_merged(f.loop, doomed, survivor)
		if new_loop.size() < 3:
			dead_faces.append(fid)
			continue
		doc.faces.set_loop(fid, new_loop)
		if f.has_holes():
			var new_holes: Array[PackedInt32Array] = []
			for ring in f.holes:
				var hole := _ring_merged(ring, doomed, survivor)
				if hole.size() >= 3:
					new_holes.append(hole)
			doc.faces.set_holes(fid, new_holes)
	for fid in dead_faces:
		doc.faces.remove(fid)

	for id in doomed:
		doc.vertices.remove(id)
	doc.vertices.set_pos(survivor, avg)
	return survivor


## True if `i`/`j` (loop indices, any order) split a loop of size `n` into two arcs that both keep
## 3+ vertices -- i.e. `a` and `b` are NOT adjacent (in either direction, including the wraparound
## pair). Shared by `split_candidate_face` and `split_face` so "legal cut" is defined exactly once.
static func _non_adjacent_loop_indices(i: int, j: int, n: int) -> bool:
	var lo := mini(i, j)
	var hi := maxi(i, j)
	return hi - lo >= 2 and n - (hi - lo) >= 2


## The face `a` and `b` should split, or -1 if no legal cut exists between them. Shared legality
## predicate for the Split toolbar button (enabled only when this returns a real id) and
## `split_face` itself, so the button can never be enabled on a cut the op then refuses. When both
## vertices sit on more than one face (stacked shapes sharing an edge/corner), the TOPMOST valid
## candidate wins -- `doc.faces.ids()` is back-to-front paint order, so the last valid match is the
## one actually visible on top; this mirrors how a click already resolves top-first elsewhere.
## Refuses a Shape Component master/instance (`ShapeComponentOps` rewrites an instance's
## loop from its master every tick, and a split master would leave the instance with no matching
## vertex count to map against).
static func split_candidate_face(doc: AssetDocument, a: int, b: int) -> int:
	if a == -1 or b == -1 or a == b:
		return -1
	var best := -1
	for fid in doc.faces.ids():
		var f := doc.faces.get_face(fid)
		if f == null or f.loop.size() < 4:
			continue
		if f.component_master or f.instance_of != -1:
			continue
		var i := f.loop.find(a)
		var j := f.loop.find(b)
		if i == -1 or j == -1:
			continue
		if not _non_adjacent_loop_indices(i, j, f.loop.size()):
			continue
		if f.has_holes() and split_hole_sides(doc, f, a, b).has(-1):
			continue
		best = fid
	return best


## Where each hole ring of `f` lands when the chord `a`-`b` (two loop vertices, non-adjacent) cuts it: 0 = the half that keeps
## the face id (the arc between them, in loop order), 1 = the new half, -1 = the chord crosses or touches that hole (the cut
## is refused: a hole is never cut through, HOLES.md). A hole is sampled along its real curve and tested against the straight chord.
static func split_hole_sides(doc: AssetDocument, f: FaceData, a: int, b: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var i := f.loop.find(a)
	var j := f.loop.find(b)
	if i == -1 or j == -1:
		out.resize(f.holes.size())
		out.fill(-1)
		return out
	var arc := PackedInt32Array()
	for k in range(mini(i, j), maxi(i, j) + 1):
		arc.append(int(f.loop[k]))
	var keep_poly := FaceBoundarySampler.loop_polygon(doc, arc)
	var ca := doc.vertices.get_pos(a)
	var cb := doc.vertices.get_pos(b)
	for hole in FaceBoundarySampler.hole_polygons(doc, f):
		out.append(_hole_side(hole, ca, cb, keep_poly))
	return out


static func _hole_side(hole: PackedVector2Array, ca: Vector2, cb: Vector2, keep_poly: PackedVector2Array) -> int:
	var n := hole.size()
	for k in n:
		var p := hole[k]
		if Geometry2D.segment_intersects_segment(p, hole[(k + 1) % n], ca, cb) != null:
			return -1
		if Geometry2D.get_closest_point_to_segment(p, ca, cb).distance_to(p) <= HoleFit.RIM_EPS:
			return -1
	return 0 if Geometry2D.is_point_in_polygon(hole[0], keep_poly) else 1


## One of `split_face`'s two "outer" boundary edges after the cut: the segment between `old_v` (one
## of the original `a`/`b`) and `keep_v` (its other-arc neighbor, unaffected by the cut) must now
## run to `new_v` (the new half's own fresh copy of `old_v`) instead, since `old_v` no longer
## belongs to that arc. If nothing else still needs the edge in its old form -- checked against the
## doc's CURRENT state, so this must run only after `face_id`'s own loop has already been shrunk to
## `loop_keep`, or `face_id` would still count as a claimant of its own soon-to-be-orphaned edge --
## it's simply repointed in place (`EdgeStore.set_endpoints`, moving ONLY the `old_v` end so the
## edge's a/b roles -- and with them its per-endpoint curve handles -- survive), which keeps its
## curve/name/hidden untouched for free rather than needing a copy. If some other face still needs the original
## untouched (two shapes explicitly glued together along that edge via a shared vertex -- rare, but
## the same vertex-sharing this op otherwise refuses to introduce), it's left alone and a fresh edge
## is minted instead, with the curve copied across (`CurveEdgeOps.copy_edge_curve`) so a bowed boundary keeps
## its bow on the new half too.
static func _rewire_split_boundary_edge(doc: AssetDocument, old_v: int, keep_v: int, new_v: int, layer: int) -> void:
	var eid := doc.edges.find_between(old_v, keep_v)
	if eid == -1:
		TopologyOps.connect_vertices(doc, new_v, keep_v, layer)
		return
	if not TopologyQueries.edge_owned_by_any_face(doc, eid):
		# Only the endpoint that IS old_v moves, so the edge keeps its own a/b roles: a CUBIC edge
		# anchors cp1 to `a` and cp2 to `b`, so writing a fixed (new_v, keep_v) order would re-anchor
		# both handles to the opposite ends whenever the edge happened to be stored the other way
		# round, silently garbling the bow.
		var e := doc.edges.get_edge(eid)
		if e.a == old_v:
			doc.edges.set_endpoints(eid, new_v, e.b)
		else:
			doc.edges.set_endpoints(eid, e.a, new_v)
		return
	TopologyOps.connect_vertices(doc, new_v, keep_v, layer)
	CurveEdgeOps.copy_edge_curve(doc, old_v, keep_v, new_v, keep_v)


## Cuts `face_id` into two faces along a new straight edge between `a` and `b` (both must already be
## non-adjacent vertices of its loop -- see `split_candidate_face`, which this re-validates through
## rather than trusting the caller). The ORIGINAL face id keeps the arc from `a` to `b`, `a`/`b`
## included (so its Layers-panel identity, name, side tags and z-order all survive untouched, and
## `a`/`b` themselves stay exactly as selected). The OTHER arc becomes a brand-new face -- but with
## its own FRESH pair of vertices standing in for `a`/`b` (same positions, new ids), never the
## originals: the two halves must end up sharing NO vertex or edge at all, same reasoning
## every minted shape gets fresh vertices rather than reusing a coincident one. Sharing
## would otherwise mean the two halves silently act as one shape again -- Shape-mode's click-select
## floods through any shared vertex (`TopologyQueries.connected_component`), and dragging one half's cut
## corner would drag the other's too. The two chord edges (the original `a`-`b`, and the new pair's
## own copy) end up exactly coincident, an ordinary instance of the "coincident-but-topologically-
## unlinked edges" state `CurveMatch` already exists to reconcile (see `.claude/docs/CURVES.md`) --
## bending one half's cut line and running Match Vertices copies it onto the other. The new pair's
## other 2 boundary edges (to the rest of the other arc) are handled by `_rewire_split_boundary_edge`
## rather than left dangling on the old vertices. The new face is
## placed directly behind the original (`place_behind`) so the two stay adjacent in paint order, and
## inherits `fill`, `gradient` (cloned -- axis points are world-space, so the copy needs no transform
## to stay visually in place), `pattern_recipe`, `tint_target`, `hidden`, `part_of`
## and the whole painted outline
## (`outline_width`/`outline_color`/`outline_align`/`outline_join` -- an outline is paint, same as fill,
## see .claude/docs/SHAPE_OUTLINES.md). Deliberately NOT copied:
## `name`/`side`/`side_v`/`side_r`/`use_parent_name` -- one half keeping the tags and the other
## getting a plain copy would immediately collide under the parent-name pattern (see CLAUDE.md
## "Parent-name pattern"), so the new half comes up untagged and the user retags it.
## Returns the new face id, or -1 on an illegal cut (nothing is mutated in that case).
static func split_face(doc: AssetDocument, face_id: int, a: int, b: int) -> int:
	var f := doc.faces.get_face(face_id)
	if f == null:
		return -1
	var i := f.loop.find(a)
	var j := f.loop.find(b)
	if i == -1 or j == -1:
		return -1
	var n := f.loop.size()
	if not _non_adjacent_loop_indices(i, j, n):
		return -1
	if f.component_master or f.instance_of != -1:
		return -1
	# Each hole goes with the half it lies on; a chord through one is no cut (split_candidate_face refuses it too).
	var hole_sides := split_hole_sides(doc, f, a, b)
	if hole_sides.has(-1):
		return -1
	var holes_keep: Array[PackedInt32Array] = []
	var holes_new: Array[PackedInt32Array] = []
	for k in hole_sides.size():
		if hole_sides[k] == 0:
			holes_keep.append(f.holes[k])
		else:
			holes_new.append(f.holes[k])
	var lo := mini(i, j)
	var hi := maxi(i, j)
	var loop_keep := PackedInt32Array()
	for k in range(lo, hi + 1):
		loop_keep.append(int(f.loop[k]))
	var v_lo := int(f.loop[lo])
	var v_hi := int(f.loop[hi])
	# The other arc's own neighbors of the 2 cut vertices -- guaranteed to exist and be distinct
	# from v_lo/v_hi (the non-adjacency check above already requires that arc to hold 3+ vertices),
	# captured now because reading them off f.loop after set_loop below would see the shrunk loop.
	var other_first := int(f.loop[(hi + 1) % n])
	var other_last := int(f.loop[(lo - 1 + n) % n])
	var v_lo2 := doc.vertices.add(doc.vertices.get_pos(v_lo))
	var v_hi2 := doc.vertices.add(doc.vertices.get_pos(v_hi))
	var loop_new := PackedInt32Array()
	loop_new.append(v_hi2)
	for k in range(hi + 1, n):
		loop_new.append(int(f.loop[k]))
	for k in range(0, lo):
		loop_new.append(int(f.loop[k]))
	loop_new.append(v_lo2)
	var layer := f.layer
	var fill := f.fill
	var gradient: FaceGradient = f.gradient
	var pattern_recipe := f.pattern_recipe
	var tint_target := f.tint_target
	var layer_outline_excluded := f.layer_outline_excluded
	var hidden := f.hidden
	# Splitting one outline of a compound (.claude/docs/COMPOUND_SHAPES.md) leaves both halves in it:
	# the new half joins the same primary (the original id stays the primary when it was one).
	var part_of := f.part_of if f.part_of != -1 else (face_id if not CompoundOps.find_parts(doc, face_id).is_empty() else -1)
	var outline_width := f.outline_width
	var outline_color := f.outline_color
	var outline_align := f.outline_align
	var outline_join := f.outline_join
	TopologyOps.connect_vertices(doc, a, b, layer)
	doc.faces.set_loop(face_id, loop_keep)
	if not hole_sides.is_empty():
		doc.faces.set_holes(face_id, holes_keep)
	TopologyOps.connect_vertices(doc, v_hi2, v_lo2, layer)
	# The new half's other 2 boundary sides (its own copy of the a/b endpoints -> their other-arc
	# neighbors) don't exist as edges yet -- the original ones still run to v_hi/v_lo, not v_hi2/
	# v_lo2 -- so each is rewired (or freshly minted alongside the original, if something else still
	# needs that untouched) now that face_id's own loop no longer claims them.
	_rewire_split_boundary_edge(doc, v_hi, other_first, v_hi2, layer)
	_rewire_split_boundary_edge(doc, v_lo, other_last, v_lo2, layer)
	var nfid := doc.faces.add(loop_new, layer, fill)
	if not holes_new.is_empty():
		doc.faces.set_holes(nfid, holes_new)
	if gradient != null:
		doc.faces.set_gradient(nfid, gradient.clone())
	var nf := doc.faces.get_face(nfid)
	nf.pattern_recipe = pattern_recipe
	nf.tint_target = tint_target
	nf.layer_outline_excluded = layer_outline_excluded
	nf.hidden = hidden
	nf.part_of = part_of
	nf.outline_width = outline_width
	nf.outline_color = outline_color
	nf.outline_align = outline_align
	nf.outline_join = outline_join
	doc.faces.place_behind(nfid, face_id)
	return nfid
