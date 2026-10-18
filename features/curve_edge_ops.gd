class_name CurveEdgeOps
extends RefCounted
## Edit-by-curve operations on a set of edges: mirror a curve across an axis or onto its neighbour, continue a curve
## from an adjacent edge, auto-fit from the curved neighbours, set a whole selection's curve kind, and the
## "does any / what do all of them share" queries behind the Curve panel. Pure statics over a document.

## Copies curve shape (kind + mirrored cp1/cp2) from each keep-side edge in `edge_ids` onto its
## already-existing mirror-image edge on the opposite side of the selection's own bounding-box axis
## -- the curve-only counterpart to Mirror Shape (ShapeMirror). Unlike it, this never creates,
## deletes, or moves a vertex or edge; it only overwrites curve fields on an edge that's already
## there (typically produced by Mirror Shape or a hand-authored symmetric shape). `dir` picks the
## mirror axis + which side is authoritative, same `TransformOps.MirrorShapeDir` as Mirror Shape. A keep-side
## edge whose mirror image can't be found (no vertex at the reflected position, or no edge between
## the two reflected vertices) is silently left alone -- an unpaired edge in the selection is not an
## error. Returns the ids of edges actually overwritten.
static func mirror_edge_curves(doc: AssetDocument, edge_ids: Array, dir: int) -> Array[int]:
	var vertex_ids: Array = []
	for e_id in edge_ids:
		var e := doc.edges.get_edge(int(e_id))
		if e != null:
			vertex_ids.append(e.a)
			vertex_ids.append(e.b)
	if vertex_ids.size() < 2:
		return []
	var axis_vertical := dir == TransformOps.MirrorShapeDir.LEFT_TO_RIGHT or dir == TransformOps.MirrorShapeDir.RIGHT_TO_LEFT
	var keep_low := dir == TransformOps.MirrorShapeDir.LEFT_TO_RIGHT or dir == TransformOps.MirrorShapeDir.TOP_TO_BOTTOM
	var bbox := TransformOps.vertex_bbox(doc, vertex_ids)
	var min_v: Vector2 = bbox["min"]
	var max_v: Vector2 = bbox["max"]
	var axis2 := (min_v.x + max_v.x) if axis_vertical else (min_v.y + max_v.y)
	var extent := (max_v.x - min_v.x) if axis_vertical else (max_v.y - min_v.y)
	if is_equal_approx(extent, 0.0):
		return []

	# KEEP vs REPLACE against this selection's bbox midline.
	var is_replace := func(vid: int) -> bool:
		var p := doc.vertices.get_pos(vid)
		var coord := p.x if axis_vertical else p.y
		var d := 2.0 * coord - axis2
		return d > 0.0 if keep_low else d < 0.0

	var mirror_pos := func(p: Vector2) -> Vector2:
		return Vector2(axis2 - p.x, p.y) if axis_vertical else Vector2(p.x, axis2 - p.y)

	var touched: Array[int] = []
	for e_id in edge_ids:
		var eid := int(e_id)
		var e := doc.edges.get_edge(eid)
		if e == null:
			continue
		if is_replace.call(e.a) or is_replace.call(e.b):
			continue  # only a fully keep-side edge donates its curve -- a replace-side or axis-straddling edge in the selection is simply skipped
		var ma := doc.vertices.find_at(mirror_pos.call(doc.vertices.get_pos(e.a)))
		var mb := doc.vertices.find_at(mirror_pos.call(doc.vertices.get_pos(e.b)))
		if ma == -1 or mb == -1:
			continue
		var target_eid := doc.edges.find_between(ma, mb)
		if target_eid == -1 or target_eid == eid:
			continue
		var te := doc.edges.get_edge(target_eid)
		var m_cp1 := TransformOps.mirror_offset(e.cp1, axis_vertical)
		var m_cp2 := TransformOps.mirror_offset(e.cp2, axis_vertical)
		var m_extra_cp1: Array[Vector2] = []
		for v in e.extra_cp1:
			m_extra_cp1.append(TransformOps.mirror_offset(v, axis_vertical))
		var m_extra_cp2: Array[Vector2] = []
		for v in e.extra_cp2:
			m_extra_cp2.append(TransformOps.mirror_offset(v, axis_vertical))
		te.curve = e.curve
		# CUBIC's cp1/cp2 (and their extra_cp1/extra_cp2 "force" handles, see CLAUDE.md "Multi-handle
		# curved edges") are endpoint-relative (cp1/extra_cp1 near a, cp2/extra_cp2 near b) -- if the
		# matched edge's own a/b run opposite to the source's mirrored a/b, the two slots swap ends
		# too. QUAD's lone cp1 slot is a chord-midpoint offset instead (the cp2 slot always unused/
		# zero), so it never needs this swap -- a real polygon's opposite boundary edges are normally
		# stored in reversed a/b order (the loop runs one side top-to-bottom, the other bottom-to-
		# top), so applying the CUBIC swap to a QUAD edge would shove its actual bow into the ignored
		# cp2 slot and zero out the visible curve.
		if e.curve == EdgeData.CurveKind.CUBIC and te.a != ma:
			te.cp1 = m_cp2
			te.cp2 = m_cp1
			te.extra_cp1 = m_extra_cp2
			te.extra_cp2 = m_extra_cp1
		else:
			te.cp1 = m_cp1
			te.cp2 = m_cp2
			te.extra_cp1 = m_extra_cp1
			te.extra_cp2 = m_extra_cp2
		touched.append(target_eid)
	return touched


## Curve mode's "continue curve" bend (a plain click's auto-fit): bends `target_eid` (straight or already curved)
## so its tangent at the vertex it shares with `source_eid` matches `source_eid`'s own tangent there
## -- the bow continues across the shared vertex with no visible kink. `source_eid` must already be
## curved (a straight edge has no tangent to continue) and the two edges must share exactly one
## vertex. Promotes a STRAIGHT/QUAD target to QUAD (its one control point IS the tangent at both
## ends, so setting the shared-vertex tangent is the whole job); a CUBIC target keeps its far handle
## untouched and only the near slot (`cp1` if the shared vertex is `a`, `cp2` if `b`) is overwritten
## -- whichever kind, the touched slot's extra "force" handles are cleared so the primary offset
## alone (not a blend) satisfies the tangent exactly. The new handle's offset from the shared vertex
## scales with `target_eid`'s own chord length relative to `source_eid`'s (same offset-to-chord-
## length ratio as the source), so the bow looks proportioned instead of comically over/undersized on
## a much longer/shorter neighbor. Returns false (no mutation) if the source isn't curved, the edges
## don't share a vertex, or either chord/the source's own handle offset is degenerate (zero length --
## direction undefined).
static func continue_curve_to_neighbor(doc: AssetDocument, source_eid: int, target_eid: int) -> bool:
	var src := doc.edges.get_edge(source_eid)
	var tgt := doc.edges.get_edge(target_eid)
	if src == null or tgt == null or src.curve == EdgeData.CurveKind.STRAIGHT:
		return false
	var shared := _edges_shared_vertex(src, tgt)
	if shared == -1:
		return false
	var src_pa := doc.vertices.get_pos(src.a)
	var src_pb := doc.vertices.get_pos(src.b)
	var tgt_pa := doc.vertices.get_pos(tgt.a)
	var tgt_pb := doc.vertices.get_pos(tgt.b)
	var v_pos := doc.vertices.get_pos(shared)
	var near_control := _edge_near_control(src, shared, src_pa, src_pb)
	var d := v_pos - near_control  # direction continuing straight past the shared vertex, away from src
	if d.length_squared() < 0.0001:
		return false
	var chord_src := (src_pb - src_pa).length()
	var chord_tgt := (tgt_pb - tgt_pa).length()
	if chord_src < 0.0001 or chord_tgt < 0.0001:
		return false
	var new_control := v_pos + d * (chord_tgt / chord_src)
	if tgt.curve == EdgeData.CurveKind.CUBIC:
		if shared == tgt.a:
			tgt.cp1 = new_control - tgt_pa
			tgt.extra_cp1.clear()
		else:
			tgt.cp2 = new_control - tgt_pb
			tgt.extra_cp2.clear()
	else:
		tgt.curve = EdgeData.CurveKind.QUAD
		tgt.cp1 = new_control - (tgt_pa + tgt_pb) * 0.5
		tgt.extra_cp1.clear()
	return true


## The control point of curved edge `e` nearest shared vertex `v` -- QUAD has only the one (chord-
## midpoint-anchored) control; CUBIC's `cp1`/`cp2` are each anchored to a specific endpoint (`a`/`b`
## respectively), so whichever one touches `v` is the one that determines the tangent there.
static func _edge_near_control(e: EdgeData, v: int, pa: Vector2, pb: Vector2) -> Vector2:
	var controls := e.abs_controls(pa, pb)
	if e.curve == EdgeData.CurveKind.CUBIC:
		return controls[0] if v == e.a else controls[1]
	return controls[0]


## The vertex `e1`/`e2` share, or -1 if they share none (or share two -- a degenerate duplicate edge).
static func _edges_shared_vertex(e1: EdgeData, e2: EdgeData) -> int:
	if e1.a == e2.a or e1.a == e2.b:
		return e1.a
	if e1.b == e2.a or e1.b == e2.b:
		return e1.b
	return -1


## First curved edge touching vertex `v` (other than `exclude_eid`), by EdgeStore.using_vertex's
## scan order -- or -1 if none. Used by auto_fit_curve_from_neighbors/has_curved_neighbor below to
## find a tangent to continue; if more than one curved edge shares `v`, the first one found wins
## (no precedent elsewhere in the codebase for picking among several).
static func _first_curved_neighbor(doc: AssetDocument, v: int, exclude_eid: int) -> int:
	for eid in doc.edges.using_vertex(v):
		if eid == exclude_eid:
			continue
		var e: EdgeData = doc.edges.get_edge(eid)
		if e.curve != EdgeData.CurveKind.STRAIGHT:
			return eid
	return -1


## Cheap, read-only check for whether auto_fit_curve_from_neighbors(doc, edge_id) would actually
## change anything -- lets a plain-click gesture decide whether to open an undo change *before*
## calling it, since ctx.begin_change() unconditionally snapshots (no diff-after check exists).
static func has_curved_neighbor(doc: AssetDocument, edge_id: int) -> bool:
	var e := doc.edges.get_edge(edge_id)
	if e == null or e.curve != EdgeData.CurveKind.STRAIGHT:
		return false
	return _first_curved_neighbor(doc, e.a, edge_id) != -1 or _first_curved_neighbor(doc, e.b, edge_id) != -1


## Curve mode's plain-click auto-continue: bends a still-STRAIGHT edge to match its curved
## neighbor(s)' tangent(s) at their shared vertex/vertices, so clicking an edge next to an already-
## bowed run continues the bow with no extra input -- unlike continue_curve_to_neighbor above, this
## needs no pre-selected source edge or Alt held; it looks at `edge_id`'s own two endpoints.
## If only one endpoint has a curved neighbor, delegates straight to continue_curve_to_neighbor
## (promotes to QUAD, one shared tangent -- identical case, no new math needed). If both endpoints
## do, promotes to CUBIC and sets cp1/cp2 independently, each mirroring continue_curve_to_neighbor's
## reflect-through-the-vertex construction against its own neighbor and scaled by this edge's chord
## length relative to that neighbor's own. Returns false (no mutation) if the edge is already
## curved, has no curved neighbor at either end, or a chord involved (this edge's or a neighbor's)
## is degenerate.
static func auto_fit_curve_from_neighbors(doc: AssetDocument, edge_id: int) -> bool:
	var e := doc.edges.get_edge(edge_id)
	if e == null or e.curve != EdgeData.CurveKind.STRAIGHT:
		return false
	var pa := doc.vertices.get_pos(e.a)
	var pb := doc.vertices.get_pos(e.b)
	var chord := (pb - pa).length()
	if chord < 0.0001:
		return false
	var nbr_a := _first_curved_neighbor(doc, e.a, edge_id)
	var nbr_b := _first_curved_neighbor(doc, e.b, edge_id)
	if nbr_a == -1 and nbr_b == -1:
		return false
	if nbr_a == -1 or nbr_b == -1:
		return continue_curve_to_neighbor(doc, nbr_a if nbr_a != -1 else nbr_b, edge_id)

	var na := doc.edges.get_edge(nbr_a)
	var na_pa := doc.vertices.get_pos(na.a)
	var na_pb := doc.vertices.get_pos(na.b)
	var chord_na := (na_pb - na_pa).length()
	var d_a := pa - _edge_near_control(na, e.a, na_pa, na_pb)
	if chord_na < 0.0001 or d_a.length_squared() < 0.0001:
		return false

	var nb := doc.edges.get_edge(nbr_b)
	var nb_pa := doc.vertices.get_pos(nb.a)
	var nb_pb := doc.vertices.get_pos(nb.b)
	var chord_nb := (nb_pb - nb_pa).length()
	var d_b := pb - _edge_near_control(nb, e.b, nb_pa, nb_pb)
	if chord_nb < 0.0001 or d_b.length_squared() < 0.0001:
		return false

	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = d_a * (chord / chord_na)
	e.cp2 = d_b * (chord / chord_nb)
	e.extra_cp1.clear()
	e.extra_cp2.clear()
	return true


## Sets every edge in `edge_ids` to `kind` (an EdgeData.CurveKind), converting each one's control
## points via EdgeData.set_kind_converted so the drawn curves stay put instead of jumping. Returns
## how many edges actually changed -- edges already of that kind (and missing ids) are skipped, so a
## caller can avoid opening an undo step for a no-op. Pure op: the caller owns begin_change/end_change.
static func set_edges_curve_kind(doc: AssetDocument, edge_ids: Array[int], kind: int) -> int:
	var changed := 0
	for eid in edge_ids:
		var e := doc.edges.get_edge(eid)
		if e == null:
			continue
		var pa := Vector2(doc.vertices.get_pos(e.a))
		var pb := Vector2(doc.vertices.get_pos(e.b))
		if e.set_kind_converted(pa, pb, kind):
			changed += 1
	return changed


## Mirrors slot `from_slot`'s bow onto the opposite endpoint on every CUBIC edge in `edge_ids`
## (EdgeData.mirror_slot), making each one symmetric about its own middle. Non-CUBIC edges are
## skipped -- only CUBIC has two slots to mirror between. Returns how many edges changed. Pure op:
## the caller owns begin_change/end_change.
static func mirror_edge_curve_slots(doc: AssetDocument, edge_ids: Array[int], from_slot: int) -> int:
	var changed := 0
	for eid in edge_ids:
		var e := doc.edges.get_edge(eid)
		if e == null:
			continue
		var pa := Vector2(doc.vertices.get_pos(e.a))
		var pb := Vector2(doc.vertices.get_pos(e.b))
		if e.mirror_slot(pa, pb, from_slot):
			changed += 1
	return changed


## Whether any edge in `edge_ids` IS `kind` -- the read-only gate mirror_edge_curve_slots' caller
## uses to skip ctx.begin_change() when the selection holds nothing it could act on.
static func any_edge_of_kind(doc: AssetDocument, edge_ids: Array[int], kind: int) -> bool:
	for eid in edge_ids:
		var e := doc.edges.get_edge(eid)
		if e != null and e.curve == kind:
			return true
	return false


## Read-only counterpart to set_edges_curve_kind: whether calling it with `kind` would change
## anything, so a caller can skip ctx.begin_change() (which snapshots unconditionally) on a no-op.
static func any_edge_of_other_kind(doc: AssetDocument, edge_ids: Array[int], kind: int) -> bool:
	for eid in edge_ids:
		var e := doc.edges.get_edge(eid)
		if e != null and e.curve != kind:
			return true
	return false


## The EdgeData.CurveKind every edge in `edge_ids` shares, or -1 when the set is empty, holds no
## resolvable edge, or mixes kinds -- the "nothing definite to show" answer a radio-style UI needs
## so it can un-press every option rather than lie about a mixed selection.
static func common_curve_kind(doc: AssetDocument, edge_ids: Array[int]) -> int:
	var kind := -1
	for eid in edge_ids:
		var e := doc.edges.get_edge(eid)
		if e == null:
			continue
		if kind == -1:
			kind = e.curve
		elif kind != e.curve:
			return -1
	return kind


## Copies edge-curve data (kind + control-point offsets) from the edge running `src_from` ->
## `src_to` onto the edge running `dst_from` -> `dst_to`, so a bowed source edge makes its
## counterpart bow too instead of cutting a straight chord across the bulge -- cp1/cp2 are stored as
## *relative* offsets (see EdgeData's class doc), so copying them verbatim reproduces the same
## relative bow at the destination edge's own endpoints for free, already on whatever grid the
## source handles were already snapped to. No real curve-offset math (Minkowski sum) is attempted,
## same "cheap approximation" every other offset helper in this file (`ScaleOps._inset_loop`) accepts.
## QUAD's single control point is anchored to the chord midpoint, so
## it copies as-is regardless of either edge's stored a/b direction; CUBIC's two handles are each
## anchored to a specific endpoint (Inkscape-style), so they're swapped whenever the source and
## destination edges disagree on which way they're stored relative to the shared loop-walk
## direction. No-op if either edge is missing. Used by `VertexEdgeOps.split_face` (dst is the new half's own rewired boundary edge).
static func copy_edge_curve(doc: AssetDocument, src_from: int, src_to: int,
		dst_from: int, dst_to: int) -> void:
	var src_eid := doc.edges.find_between(src_from, src_to)
	var dst_eid := doc.edges.find_between(dst_from, dst_to)
	if src_eid == -1 or dst_eid == -1:
		return
	var se := doc.edges.get_edge(src_eid)
	var de := doc.edges.get_edge(dst_eid)
	de.curve = se.curve
	if se.curve == EdgeData.CurveKind.STRAIGHT:
		de.cp1 = Vector2.ZERO
		de.cp2 = Vector2.ZERO
		de.extra_cp1.clear()
		de.extra_cp2.clear()
		return
	if se.curve == EdgeData.CurveKind.QUAD:
		de.cp1 = se.cp1
		de.cp2 = Vector2.ZERO
		de.extra_cp1 = se.extra_cp1.duplicate()
		de.extra_cp2.clear()
		return
	var flip := (se.a != src_from) != (de.a != dst_from)
	if flip:
		de.cp1 = se.cp2
		de.cp2 = se.cp1
		de.extra_cp1 = se.extra_cp2.duplicate()
		de.extra_cp2 = se.extra_cp1.duplicate()
	else:
		de.cp1 = se.cp1
		de.cp2 = se.cp2
		de.extra_cp1 = se.extra_cp1.duplicate()
		de.extra_cp2 = se.extra_cp2.duplicate()
