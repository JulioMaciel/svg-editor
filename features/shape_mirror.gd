class_name ShapeMirror
extends RefCounted
## Mirror Shape: one side of a selection is replaced by the mirror image of the other, about an axis
## the selection itself suggests. See .claude/docs/MIRROR.md.
##
## Pure: `mirror` mutates the document it is handed, `preview` runs that very function on a scratch
## clone and returns the ghost -- the same code on the same input, so the preview IS the result
## (FitCanvas's clone idiom). No UI, no history: the caller wraps `mirror` in one
## begin_change/end_change pair.
##
## The rules, in one place:
## - AXIS (`axis_for`): a half-drawn shape with a flat cut facing the mirror direction is completed
##   across that cut (CUT); else the line through the shape's top and bottom apexes when they agree
##   (APEX); else whichever of the bbox middle / top apex / bottom apex the shape is most symmetric
##   about (BEST_FIT).
## - Every vertex is KEEP, REPLACE or ON_AXIS. An edge a splice runs KEEP -> REPLACE across is SPLIT
##   exactly where it crosses the axis (a new ON_AXIS vertex, the kept half of its curve untouched) --
##   unless its REPLACE end already sits at the mirror image of its KEEP end (a BRIDGE, e.g. a
##   rectangle's top side), which is kept and made symmetric instead. Nothing is split for a face
##   that is then skipped.
## - A face with ONE run of KEEP vertices between two boundary points is SPLICED (kept run + its
##   mirror image). A face wholly on the keep side is PAIRED with the replace-side face its image
##   overlaps most (that face keeps its id, name and paint, only its outline is rewritten) or COPIED
##   as a new face; a face wholly on the replace side with no partner is deleted. A face that only
##   touches the axis is paired when its counterpart exists (a Split's halves) and otherwise
##   extended across it (a half-drawn shape). Lines follow the same rules as open chains.
## - A HOLED face is mirrored ring by ring (MIRROR.md "Holes"): spliced, each hole wholly on the keep side is kept AND
##   imaged, one wholly on the replace side is dropped, one across the axis is spliced like the outer; a whole part is
##   paired/copied with every ring imaged. A hole that cannot be planned makes the face COMPLEX (left untouched).
## - Images are minted per vertex ID, never looked up by position across the document
##   (VertexStore.find_at welded a mirrored corner onto whatever unrelated shape sat there); only a
##   replace-side vertex of the selection itself at the exact image position is reused.

enum AxisMode { APEX, CUT, BEST_FIT }

const KEEP := 0
const REPLACE := 1
const ON_AXIS := 2

## TopologyOps.COINCIDENT_EPS: two positions this close are the same point (float noise), and a
## vertex this close to the axis is ON it.
const EPS := 0.005
## Top/bottom apex centers closer than this agree on one axis.
const APEX_TOL := 0.05
## A CUT's straight on-axis edges must span at least this share of the shape's height.
const CUT_SPAN := 0.5
## Mean reflected-sample distance, as a share of the shape's width, under which a shape already
## counts as symmetric (and so is never "completed" across a flat side instead).
const SYM_TOL := 0.1
const MAX_SAMPLES := 400
const ROOT_SAMPLES := 64
const ROOT_ITERS := 48
## Bboxes are grown by this before the pairing IoU, so a flat Line still has an area to overlap.
const PAIR_GROW := 0.05

enum _Plan { UNTOUCHED, SPLICE, WHOLE_KEEP, WHOLE_REPLACE, COMPLEX }


## Why `target` cannot be mirrored in direction `dir` (a TopologyOps.MirrorShapeDir), or "" when it
## can. Checked by the caller BEFORE begin_change(), so a refusal pushes no undo step.
static func refusal(doc: AssetDocument, target: Dictionary, dir: int) -> String:
	return String(axis_for(doc, target, dir)["refusal"])


## The axis `mirror` would use: `{refusal, coord, vertical, keep_low, mode, u_min, u_max}` -- `coord`
## is the axis's x (vertical axis) or y, `u_min`/`u_max` the selection's extent along it.
static func axis_for(doc: AssetDocument, target: Dictionary, dir: int) -> Dictionary:
	return _axis(doc, _scope(doc, target), dir)


## Mirrors `target` (a `TopologyOps.selection_target`-shaped dict) in direction `dir`. Returns the
## resulting geometry for re-selection ({vertices, edges, faces}), the axis, and what happened:
## spliced / paired / copied / removed / skipped_complex / skipped_ineligible / self_crossing counts,
## plus `copy_source` (new face id -> the face it copies). A refused call mutates nothing and
## returns the refusal in `refusal`.
static func mirror(doc: AssetDocument, target: Dictionary, dir: int) -> Dictionary:
	var s := _scope(doc, target)
	var axis := _axis(doc, s, dir)
	var out := _blank(axis)
	out["skipped_ineligible"] = s.skipped
	if not String(axis["refusal"]).is_empty():
		return out
	var m := MirrorBuild.new(doc, s, axis)
	m.run(out)
	return out


## The ghost of `mirror(doc, target, dir)`, built by running it on a scratch clone -- `doc` itself
## is never touched. Returns the CanvasView.set_shape_ghost_in_place payload (meshes, colors,
## indices, ring_fids, hidden, outlines) plus the axis segment (`axis_a`/`axis_b`, world space) and
## the `mirror` result dict (`result`). A face the mirror COPIES rides in its source's own paint
## slot (their meshes concatenated), since it has no id in `doc` yet.
static func preview(doc: AssetDocument, target: Dictionary, dir: int) -> Dictionary:
	var out := {
		"refusal": "", "meshes": [] as Array[PackedVector2Array], "colors": PackedColorArray(),
		"indices": [] as Array[PackedInt32Array], "ring_fids": PackedInt32Array(),
		"hidden": PackedInt32Array(), "outlines": [] as Array[PackedVector2Array],
		"axis_a": Vector2.ZERO, "axis_b": Vector2.ZERO, "result": {},
	}
	var s := _scope(doc, target)
	var axis := _axis(doc, s, dir)
	out["refusal"] = axis["refusal"]
	if not String(axis["refusal"]).is_empty():
		return out
	var clone := AssetDocument.new()
	var snap := doc.snapshot()
	snap["reference"] = {}  # never needed, and restoring it would decode the PNG
	clone.restore(snap)
	var res := mirror(clone, target, dir)
	out["result"] = res
	var copy_source: Dictionary = res["copy_source"]

	var slot_world: Dictionary[int, PackedVector2Array] = {}
	var slot_idx: Dictionary[int, PackedInt32Array] = {}
	var slot_color: Dictionary[int, Color] = {}
	var outlines: Array[PackedVector2Array] = []
	for f_id in res["faces"]:
		var fid := int(f_id)
		var f := clone.faces.get_face(fid)
		if f == null or f.hidden:
			continue
		var slot := fid if doc.faces.has(fid) else int(copy_source.get(fid, -1))
		if slot == -1:
			continue
		var ring := FaceBoundarySampler.face_polygon(clone, f)
		outlines.append(ring)
		var holes := FaceBoundarySampler.hole_polygons(clone, f)
		outlines.append_array(holes)
		var filled := FillTriangulator.holed(ring, holes)
		var world: PackedVector2Array = slot_world.get(slot, PackedVector2Array())
		var idx: PackedInt32Array = slot_idx.get(slot, PackedInt32Array())
		var offset := world.size()
		world.append_array(filled["world"])
		for k in (filled["idx"] as PackedInt32Array):
			idx.append(k + offset)
		slot_world[slot] = world
		slot_idx[slot] = idx
		if not slot_color.has(slot) or doc.faces.has(fid):
			slot_color[slot] = f.gradient.to_gradient().sample(0.5) if f.gradient != null else f.fill
	var meshes: Array[PackedVector2Array] = []
	var indices: Array[PackedInt32Array] = []
	var colors := PackedColorArray()
	var ring_fids := PackedInt32Array()
	for slot in slot_world:
		meshes.append(slot_world[slot])
		indices.append(slot_idx[slot])
		colors.append(slot_color[slot])
		ring_fids.append(slot)
	var hidden := PackedInt32Array()
	for fid in s.faces:
		hidden.append(fid)
	out["meshes"] = meshes
	out["indices"] = indices
	out["colors"] = colors
	out["ring_fids"] = ring_fids
	out["hidden"] = hidden
	out["outlines"] = outlines
	var coord: float = axis["coord"]
	var u_min: float = axis["u_min"]
	var u_max: float = axis["u_max"]
	var pad := maxf((u_max - u_min) * 0.1, 1.0)
	if bool(axis["vertical"]):
		out["axis_a"] = Vector2(coord, u_min - pad)
		out["axis_b"] = Vector2(coord, u_max + pad)
	else:
		out["axis_a"] = Vector2(u_min - pad, coord)
		out["axis_b"] = Vector2(u_max + pad, coord)
	return out


static func _blank(axis: Dictionary) -> Dictionary:
	return {
		"refusal": axis["refusal"], "coord": axis["coord"], "vertical": axis["vertical"],
		"mode": axis["mode"], "vertices": [] as Array[int], "edges": [] as Array[int],
		"faces": [] as Array[int], "spliced": 0, "paired": 0, "copied": 0, "removed": 0,
		"skipped_complex": 0, "skipped_ineligible": 0, "self_crossing": 0,
		"copy_source": {},
	}


# ---------------------------------------------------------------------------------------------
# Scope
# ---------------------------------------------------------------------------------------------

static func _scope(doc: AssetDocument, target: Dictionary) -> MirrorScope:
	var s := MirrorScope.new()
	for f_id in target.get("faces", []):
		var fid := int(f_id)
		var f := doc.faces.get_face(fid)
		if f == null or f.loop.size() < 3 or s.face_set.has(fid):
			continue
		if not _face_eligible(doc, f):
			s.skipped += 1
			s.blockers.append(fid)
			continue
		s.face_set[fid] = true
		s.faces.append(fid)
	var seen_lines: Dictionary[int, bool] = {}
	for v in target.get("vertices", []):
		for lid in doc.lines.using_vertex(int(v)):
			if seen_lines.has(lid):
				continue
			seen_lines[lid] = true
			var l := doc.lines.get_line(lid)
			if l == null or l.chain.size() < 2:
				continue
			if not _layer_eligible(doc, l.layer):
				s.skipped += 1
				continue
			s.line_set[lid] = true
			s.lines.append(lid)
	for fid in s.faces:
		for ring in doc.faces.get_face(fid).rings():
			_add_sequence(doc, s, ring, true)
	for lid in s.lines:
		_add_sequence(doc, s, doc.lines.get_line(lid).chain, false)
	for e_id in target.get("edges", []):
		var eid := int(e_id)
		if s.edges.has(eid):
			continue
		var e := doc.edges.get_edge(eid)
		if e == null or not _layer_eligible(doc, e.layer) or _edge_walked(doc, e.a, e.b):
			continue
		s.standalone.append(eid)
		s.edges[eid] = true
		s.vertices[e.a] = true
		s.vertices[e.b] = true
	return s


static func _add_sequence(doc: AssetDocument, s: MirrorScope, seq: PackedInt32Array, closed: bool) -> void:
	var n := seq.size()
	for i in n:
		s.vertices[int(seq[i])] = true
		if not closed and i == n - 1:
			break
		var eid := doc.edges.find_between(int(seq[i]), int(seq[(i + 1) % n]))
		if eid != -1:
			s.edges[eid] = true


## A Shape Component's geometry is addressed by id from its instances, and a Layer Component's from its
## instance trees -- Hull and FitCanvas's Simplify refuse the same set for the same reason.
static func _face_eligible(doc: AssetDocument, f: FaceData) -> bool:
	if f.component_master or f.instance_of != -1:
		return false
	return _layer_eligible(doc, f.layer)


static func _layer_eligible(doc: AssetDocument, layer_id: int) -> bool:
	return not doc.layers.is_locked(layer_id) and not ComponentOps.in_component_tree(doc, layer_id)


## Whether any face loop or Line chain in the whole document walks the side a-b.
static func _edge_walked(doc: AssetDocument, a: int, b: int) -> bool:
	for fid in doc.faces.using_vertex(a):
		for ring in doc.faces.get_face(fid).rings():
			if _adjacent_in(ring, a, b, true):
				return true
	for lid in doc.lines.using_vertex(a):
		if _adjacent_in(doc.lines.get_line(lid).chain, a, b, false):
			return true
	return false


static func _adjacent_in(seq: PackedInt32Array, a: int, b: int, closed: bool) -> bool:
	var n := seq.size()
	var last := n if closed else n - 1
	for i in last:
		var p := int(seq[i])
		var q := int(seq[(i + 1) % n])
		if (p == a and q == b) or (p == b and q == a):
			return true
	return false


# ---------------------------------------------------------------------------------------------
# Axis
# ---------------------------------------------------------------------------------------------

static func _axis(doc: AssetDocument, s: MirrorScope, dir: int) -> Dictionary:
	var vertical := dir == TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT or dir == TopologyOps.MirrorShapeDir.RIGHT_TO_LEFT
	var keep_low := dir == TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT or dir == TopologyOps.MirrorShapeDir.TOP_TO_BOTTOM
	var out := {"refusal": "", "coord": 0.0, "vertical": vertical, "keep_low": keep_low,
		"mode": AxisMode.BEST_FIT, "u_min": 0.0, "u_max": 0.0}
	if s.vertices.is_empty():
		out["refusal"] = "Nothing to mirror -- the selection is locked or a Component"
		return out
	var c_min := INF
	var c_max := -INF
	var u_min := INF
	var u_max := -INF
	for v in s.vertices:
		var p := doc.vertices.get_pos(v)
		var c := _c(p, vertical)
		var u := _u(p, vertical)
		c_min = minf(c_min, c)
		c_max = maxf(c_max, c)
		u_min = minf(u_min, u)
		u_max = maxf(u_max, u)
	out["u_min"] = u_min
	out["u_max"] = u_max
	var c_extent := c_max - c_min
	if c_extent <= EPS:
		out["refusal"] = "Nothing to mirror -- the selection has no %s" % ("width" if vertical else "height")
		return out

	var top_c := _group_center(doc, s, u_min, vertical)
	var bot_c := _group_center(doc, s, u_max, vertical)
	var apex := (top_c + bot_c) * 0.5
	var apex_ok := absf(top_c - bot_c) <= APEX_TOL and apex > c_min + EPS and apex < c_max - EPS
	var mid := (c_min + c_max) * 0.5
	var sym := MirrorSymmetry.new(_samples(doc, s, maxf(c_extent, u_max - u_min)), vertical, c_extent,
		maxf(c_extent, u_max - u_min))

	var coord := mid
	var mode := AxisMode.BEST_FIT
	var extreme := c_max if keep_low else c_min
	var centered := minf(sym.asymmetry(mid), sym.asymmetry(apex) if apex_ok else INF)
	if _has_cut(doc, s, extreme, vertical, u_max - u_min) and centered > SYM_TOL:
		coord = extreme
		mode = AxisMode.CUT
	elif apex_ok:
		coord = apex
		mode = AxisMode.APEX
	else:
		var best := sym.asymmetry(mid)
		for cand: float in [top_c, bot_c]:
			if cand <= c_min + EPS or cand >= c_max - EPS:
				continue
			var a := sym.asymmetry(cand)
			if a < best - 1e-9:
				best = a
				coord = cand
	out["coord"] = coord
	out["mode"] = mode

	var any_keep := false
	for v in s.vertices:
		if _side(_c(doc.vertices.get_pos(v), vertical), coord, keep_low) == KEEP:
			any_keep = true
			break
	if not any_keep:
		out["refusal"] = "Nothing %s the axis to mirror" % _keep_word(vertical, keep_low)
	return out


static func _keep_word(vertical: bool, keep_low: bool) -> String:
	if vertical:
		return "left of" if keep_low else "right of"
	return "above" if keep_low else "below"


static func _c(p: Vector2, vertical: bool) -> float:
	return p.x if vertical else p.y


static func _u(p: Vector2, vertical: bool) -> float:
	return p.y if vertical else p.x


static func _side(c: float, coord: float, keep_low: bool) -> int:
	var d := c - coord
	if absf(d) <= EPS:
		return ON_AXIS
	return KEEP if (d < 0.0) == keep_low else REPLACE


## The axis-normal middle of the vertices sitting at the extreme `u_at` (a flat top counts as its
## own midpoint, a single apex as itself).
static func _group_center(doc: AssetDocument, s: MirrorScope, u_at: float, vertical: bool) -> float:
	var lo := INF
	var hi := -INF
	for v in s.vertices:
		var p := doc.vertices.get_pos(v)
		if absf(_u(p, vertical) - u_at) <= EPS:
			lo = minf(lo, _c(p, vertical))
			hi = maxf(hi, _c(p, vertical))
	return (lo + hi) * 0.5


## A half-drawn shape's flat cut: straight edges lying ON the replace-facing extreme line, together
## at least CUT_SPAN of the shape's extent along the axis.
static func _has_cut(doc: AssetDocument, s: MirrorScope, extreme: float, vertical: bool, u_extent: float) -> bool:
	if u_extent <= EPS:
		return false
	var span := 0.0
	for eid in s.edges:
		var e := doc.edges.get_edge(eid)
		if e == null or e.is_curved():
			continue
		var pa := doc.vertices.get_pos(e.a)
		var pb := doc.vertices.get_pos(e.b)
		if absf(_c(pa, vertical) - extreme) <= EPS and absf(_c(pb, vertical) - extreme) <= EPS:
			span += absf(_u(pa, vertical) - _u(pb, vertical))
	return span >= CUT_SPAN * u_extent


## The selection's boundary as evenly spaced points (curves sampled, long straight sides
## subdivided), at most MAX_SAMPLES of them -- what the symmetry score reflects and matches.
static func _samples(doc: AssetDocument, s: MirrorScope, extent: float) -> PackedVector2Array:
	var step := maxf(extent / 64.0, 0.05)
	var dense := PackedVector2Array()
	for fid in s.faces:
		var f := doc.faces.get_face(fid)
		dense.append_array(_densify(FaceBoundarySampler.face_polygon(doc, f), true, step))
		for hole in FaceBoundarySampler.hole_polygons(doc, f):
			dense.append_array(_densify(hole, true, step))
	for lid in s.lines:
		dense.append_array(_densify(FaceBoundarySampler.line_polyline(doc, doc.lines.get_line(lid)), false, step))
	for eid in s.standalone:
		var e := doc.edges.get_edge(eid)
		dense.append_array(_densify(FaceBoundarySampler.side(doc, e.a, e.b), false, step))
	if dense.size() <= MAX_SAMPLES:
		return dense
	var out := PackedVector2Array()
	var stride := float(dense.size()) / float(MAX_SAMPLES)
	for i in MAX_SAMPLES:
		out.append(dense[int(i * stride)])
	return out


static func _densify(pts: PackedVector2Array, closed: bool, step: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := pts.size()
	if n == 0:
		return out
	var last := n if closed else n - 1
	if not closed:
		out.append(pts[n - 1])
	for i in last:
		var a := pts[i]
		var b := pts[(i + 1) % n]
		var pieces := maxi(1, ceili(a.distance_to(b) / step))
		for k in pieces:
			out.append(a.lerp(b, float(k) / float(pieces)))
	return out


# ---------------------------------------------------------------------------------------------
# Curves
# ---------------------------------------------------------------------------------------------

## A curve control OFFSET reflected across an axis (x negated for a vertical axis, y for a
## horizontal one) -- offsets are vertex-relative, so no axis position enters.
static func _mirror_offset(v: Vector2, vertical: bool) -> Vector2:
	return Vector2(-v.x, v.y) if vertical else Vector2(v.x, -v.y)


static func _mirror_offsets(src: Array[Vector2], vertical: bool) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for v in src:
		out.append(_mirror_offset(v, vertical))
	return out


## Writes edge `src`'s curve, reflected, onto edge `dst`, where `dst_from` is the image of
## `src_from`: a CUBIC's handles belong to the endpoint they are anchored at, so each slot (and its
## extra handles) lands on the image of ITS endpoint whichever way either edge is stored. A QUAD's
## chord-midpoint offset needs no orientation; a straight source straightens `dst`.
static func _copy_mirrored_curve(doc: AssetDocument, src: int, src_from: int, dst: int, dst_from: int,
		vertical: bool) -> void:
	var se := doc.edges.get_edge(src)
	var de := doc.edges.get_edge(dst)
	de.curve = se.curve
	match se.curve:
		EdgeData.CurveKind.STRAIGHT:
			de.cp1 = Vector2.ZERO
			de.cp2 = Vector2.ZERO
			de.extra_cp1.clear()
			de.extra_cp2.clear()
		EdgeData.CurveKind.QUAD:
			de.cp1 = _mirror_offset(se.cp1, vertical)
			de.cp2 = Vector2.ZERO
			de.extra_cp1 = _mirror_offsets(se.extra_cp1, vertical)
			de.extra_cp2.clear()
		_:
			var from_is_a := se.a == src_from
			var near := se.cp1 if from_is_a else se.cp2
			var far := se.cp2 if from_is_a else se.cp1
			var near_x: Array[Vector2] = se.extra_cp1 if from_is_a else se.extra_cp2
			var far_x: Array[Vector2] = se.extra_cp2 if from_is_a else se.extra_cp1
			if de.a == dst_from:
				de.cp1 = _mirror_offset(near, vertical)
				de.cp2 = _mirror_offset(far, vertical)
				de.extra_cp1 = _mirror_offsets(near_x, vertical)
				de.extra_cp2 = _mirror_offsets(far_x, vertical)
			else:
				de.cp1 = _mirror_offset(far, vertical)
				de.cp2 = _mirror_offset(near, vertical)
				de.extra_cp1 = _mirror_offsets(far_x, vertical)
				de.extra_cp2 = _mirror_offsets(near_x, vertical)
